#!/usr/bin/env python3
"""Proximity Lock — system posture engine (read-only, portable).

Collects the security posture of the machine into 7 categories shown around the Halo:
  def Defense | cfg Configuration | dev Devices | exp Exposure | net Traffic | ai AI agents | priv Privacy

Design rules (so the plugin works on many different setups):
  * Everything is detected, nothing is assumed. A missing tool, sensor or service produces `na`
    ("not available here"), never a red alert. The UI hides or dims `na` rows.
  * Nothing here needs root. Anything that would need root is reported as `na`.
  * Nothing here writes to the system. Only our own state files (baseline, caches) are written, 0600.
  * Fresh installs learn a baseline on first run (trusted USB devices, Wi-Fi networks, programs that
    use the network, watched files). Later differences become `warn` until the owner accepts them.
    Exposure is the exception: a service reachable from the network is never silently "normal".
  * Slow checks (updates, CVE audit, snapshots) are cached and refreshed in the background.
"""

import glob
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
from typing import Any, Callable, Dict, List, Optional, Set, Tuple

import proximity_common as common

SCHEMA = 1
CATEGORY_IDS = ["def", "cfg", "dev", "exp", "net", "ai", "priv"]

DEFAULT_AI_NAMES = [
    "claude", "codex", "gemini", "opencode", "aider", "cursor", "copilot", "hermes",
    "ollama", "llama-server", "llama-cli", "lms", "lm-studio", "vllm", "open-webui", "jan", "koboldcpp",
]
# Programs started by this plugin's own checks must not alarm the plugin.
DEFAULT_NET_IGNORE = {"pacman", "checkupdates", "arch-audit", "apt", "apt-get"}
SENSITIVE_PORTS = {23, 445, 2375, 3306, 3389, 5432, 5900, 6379, 9200, 11211, 27017}
WILDCARD_HOSTS = {"0.0.0.0", "*", "::", ""}
STATUS_RANK = {"bad": 3, "warn": 2, "unknown": 1, "ok": 0, "info": 0, "na": -1}

RunFn = Callable[..., Optional[str]]


# ------------------------------------------------------------------ plumbing

def run_cmd(args: List[str], timeout: float = 1.5, ok_codes: Tuple[int, ...] = (0,)) -> Optional[str]:
    """Run a command and return stdout, or None if it is missing, fails or times out."""
    exe = shutil.which(args[0])
    if not exe:
        return None
    try:
        proc = subprocess.run(
            [exe] + list(args[1:]), capture_output=True, text=True, timeout=timeout, check=False,
            env=dict(os.environ, LC_ALL="C"),
        )
    except Exception:
        return None
    return proc.stdout if proc.returncode in ok_codes else None


def row(group: str, rid: str, label: str, status: str, value: str = "", vcode: str = "") -> Dict[str, str]:
    return {"g": group, "id": rid, "label": label, "status": status,
            "value": common.sanitize_text(value, 96), "vcode": vcode}


def category(cid: str, rows: List[Dict[str, str]]) -> Dict[str, Any]:
    counts = {"ok": 0, "info": 0, "warn": 0, "bad": 0, "na": 0, "unknown": 0}
    worst = "ok"
    for r in rows:
        counts[r["status"]] = counts.get(r["status"], 0) + 1
        if STATUS_RANK.get(r["status"], 0) > STATUS_RANK.get(worst, 0):
            worst = r["status"]
    visible = [r for r in rows if r["status"] != "na"]
    if not visible:
        worst = "na"
    return {"id": cid, "status": worst, "counts": counts, "rows": rows}


def split_hostport(text: str) -> Tuple[str, str]:
    text = text.strip()
    if text.startswith("["):
        host, _, port = text[1:].partition("]:")
    else:
        host, _, port = text.rpartition(":")
    return host.split("%")[0], port


def is_loopback(host: str) -> bool:
    return host.startswith("127.") or host == "::1"


def is_overlay(host: str) -> bool:
    """Tailscale / CGNAT range 100.64.0.0/10 and Tailscale ULA: private overlay networks."""
    m = re.match(r"^100\.(\d+)\.", host)
    if m and 64 <= int(m.group(1)) <= 127:
        return True
    return host.lower().startswith("fd7a:115c:a1e0")


USER_RE = re.compile(r'\("([^"]+)",pid=(\d+)')


def parse_ss(text: Optional[str]) -> List[Dict[str, Any]]:
    """Parse `ss -tnpH` style output (state column optional) into dicts."""
    out: List[Dict[str, Any]] = []
    for line in (text or "").splitlines():
        f = line.split()
        if not f:
            continue
        if f[0].isalpha() and f[0].upper() == f[0]:
            f = f[1:]
        if len(f) < 4:
            continue
        lhost, lport = split_hostport(f[2])
        phost, pport = split_hostport(f[3])
        procs = [(m.group(1), int(m.group(2))) for m in USER_RE.finditer(" ".join(f[4:]))]
        out.append({"lhost": lhost, "lport": lport, "phost": phost, "pport": pport, "procs": procs})
    return out


# ------------------------------------------------------------------ profile (what exists on this machine)

def detect_profile(sysfs: str = "/sys") -> Dict[str, Any]:
    distro = "unknown"
    osr = common.read_text("/etc/os-release") or ""
    m = re.search(r'^ID="?([^"\n]+)"?', osr, re.M)
    if m:
        distro = m.group(1).strip()
    pkg = next((p for p in ("pacman", "apt", "dnf", "zypper") if shutil.which(p)), "none")
    return {
        "distro": distro,
        "pkgManager": pkg,
        "hasBattery": bool(glob.glob(f"{sysfs}/class/power_supply/BAT*")),
        "hasBluetooth": os.path.isdir(f"{sysfs}/class/bluetooth"),
        "tools": {t: bool(shutil.which(t)) for t in
                  ("ss", "nmcli", "pactl", "pw-dump", "nvidia-smi", "tailscale", "bluetoothctl", "snapper",
                   "arch-audit", "checkupdates", "ffmpeg", "fswebcam", "docker")},
    }


# ------------------------------------------------------------------ vitals (hardware line)

_nvidia_cache: Dict[str, Any] = {"t": 0.0, "v": {}}


def _read_int(path: str) -> Optional[int]:
    t = common.read_text(path, 64)
    try:
        return int(t.strip()) if t else None
    except ValueError:
        return None


def _hwmon_temp(device_dir: str) -> Optional[int]:
    for p in sorted(glob.glob(os.path.join(device_dir, "hwmon", "hwmon*", "temp1_input"))):
        v = _read_int(p)
        if v is not None and v > 0:
            return int(round(v / 1000.0))
    return None


def _nvidia_query(run: RunFn, ttl: float = 4.0) -> Dict[str, Any]:
    now = time.time()
    if now - _nvidia_cache["t"] < ttl:
        return _nvidia_cache["v"]
    out = run(["nvidia-smi", "--query-gpu=name,temperature.gpu,utilization.gpu,memory.used,memory.total,power.draw",
               "--format=csv,noheader,nounits"], timeout=2.0)
    info: Dict[str, Any] = {}
    if out:
        parts = [p.strip() for p in out.splitlines()[0].split(",")]
        if len(parts) >= 6:
            def num(s: str) -> Optional[float]:
                try:
                    return float(s)
                except ValueError:
                    return None
            info = {"name": parts[0], "tempC": num(parts[1]), "pct": num(parts[2]),
                    "memUsedMb": num(parts[3]), "memTotalMb": num(parts[4]), "powerW": num(parts[5])}
    _nvidia_cache.update(t=now, v=info)
    return info


def collect_gpus(run: RunFn = run_cmd, sysfs: str = "/sys") -> List[Dict[str, Any]]:
    """GPUs from sysfs. A sleeping NVIDIA GPU is NOT woken up (that would drain the battery on hybrid laptops)."""
    gpus: List[Dict[str, Any]] = []
    for card in sorted(glob.glob(f"{sysfs}/class/drm/card[0-9]*")):
        if "-" in os.path.basename(card):
            continue
        dev = os.path.join(card, "device")
        vendor = (common.read_text(os.path.join(dev, "vendor"), 16) or "").strip().lower()
        if not vendor:
            continue
        g: Dict[str, Any] = {"vendor": {"0x1002": "amd", "0x10de": "nvidia", "0x8086": "intel"}.get(vendor, "other"),
                             "name": "", "pct": None, "tempC": None, "powerW": None, "memUsedMb": None,
                             "memTotalMb": None, "state": "active"}
        if g["vendor"] == "nvidia":
            runtime = (common.read_text(os.path.join(dev, "power", "runtime_status"), 32) or "").strip()
            if runtime == "suspended":
                g["state"] = "sleeping"
                g["name"] = "NVIDIA GPU"
            else:
                q = _nvidia_query(run)
                g.update({k: q.get(k) for k in ("name", "pct", "tempC", "powerW", "memUsedMb", "memTotalMb")})
                g["name"] = g["name"] or "NVIDIA GPU"
        elif g["vendor"] == "amd":
            g["name"] = "AMD GPU"
            g["pct"] = _read_int(os.path.join(dev, "gpu_busy_percent"))
            g["tempC"] = _hwmon_temp(dev)
            used, total = _read_int(os.path.join(dev, "mem_info_vram_used")), _read_int(os.path.join(dev, "mem_info_vram_total"))
            if used is not None and total:
                g["memUsedMb"], g["memTotalMb"] = round(used / 1048576), round(total / 1048576)
        else:
            g["name"] = "Intel GPU" if g["vendor"] == "intel" else "GPU"
            g["tempC"] = _hwmon_temp(dev)
        gpus.append(g)
    return gpus


def collect_disks(sysfs: str = "/sys") -> List[Dict[str, Any]]:
    disks: List[Dict[str, Any]] = []
    for ctrl in sorted(glob.glob(f"{sysfs}/class/nvme/nvme[0-9]*")):
        model = (common.read_text(os.path.join(ctrl, "model"), 64) or "").strip()
        temp = None
        for p in sorted(glob.glob(os.path.join(ctrl, "hwmon*", "temp1_input"))):
            v = _read_int(p)
            if v:
                temp = int(round(v / 1000.0))
                break
        disks.append({"name": os.path.basename(ctrl), "model": common.sanitize_text(model, 40), "tempC": temp})
    for hw in sorted(glob.glob(f"{sysfs}/class/hwmon/hwmon*")):
        if (common.read_text(os.path.join(hw, "name"), 32) or "").strip() == "drivetemp":
            v = _read_int(os.path.join(hw, "temp1_input"))
            disks.append({"name": os.path.basename(hw), "model": "SATA drive", "tempC": int(round(v / 1000.0)) if v else None})
    return disks


def collect_battery(sysfs: str = "/sys") -> Optional[Dict[str, Any]]:
    bats = sorted(glob.glob(f"{sysfs}/class/power_supply/BAT*"))
    if not bats:
        return None
    b = bats[0]
    cap = _read_int(os.path.join(b, "capacity"))
    status = (common.read_text(os.path.join(b, "status"), 32) or "").strip()
    power_uw = _read_int(os.path.join(b, "power_now"))
    if power_uw is None:
        cur, volt = _read_int(os.path.join(b, "current_now")), _read_int(os.path.join(b, "voltage_now"))
        power_uw = int(cur * volt / 1_000_000) if cur and volt else None
    ac = any(_read_int(p) == 1 for p in glob.glob(f"{sysfs}/class/power_supply/A[CD]*/online"))
    return {"pct": cap, "status": common.sanitize_text(status, 16), "watts": round(power_uw / 1_000_000, 1) if power_uw else None, "ac": ac}


def collect_vitals(run: RunFn = run_cmd, sysfs: str = "/sys") -> Dict[str, Any]:
    return {"gpus": collect_gpus(run, sysfs), "disks": collect_disks(sysfs), "battery": collect_battery(sysfs)}


# ------------------------------------------------------------------ baseline (what this owner considers normal)

def baseline_path() -> str:
    return common.env_path("PROXIMITY_LOCK_BASELINE_FILE", "proximity-lock-baseline.json")


def load_baseline() -> Optional[Dict[str, Any]]:
    b = common.load_json_file(baseline_path())
    return b if b and isinstance(b.get("files"), dict) else None


def save_baseline(cur: Dict[str, Any], keep_exposed: Optional[List[str]] = None, created: Optional[float] = None) -> Dict[str, Any]:
    b = {
        "version": 1,
        "createdAt": int(created if created is not None else time.time()),
        "files": dict(cur["files"]),
        "usb": sorted(cur["usb"]),
        "wifi": sorted(cur["wifi"]),
        "netProcs": sorted(cur["netProcs"]),
        "exposed": sorted(keep_exposed if keep_exposed is not None else cur.get("exposedKeys", [])),
        "pluginVersion": cur.get("pluginVersion", ""),
    }
    common.atomic_write_json(baseline_path(), b, mode=0o600)
    return b


# ------------------------------------------------------------------ state snapshot (facts only)

def _sha256_file(path: str, limit: int = 1_048_576) -> Optional[str]:
    try:
        h = hashlib.sha256()
        with open(path, "rb") as f:
            h.update(f.read(limit))
        return h.hexdigest()[:16]
    except OSError:
        return None


def watch_list(home: str, plugin_dir: str, extra: Optional[List[str]] = None) -> List[Tuple[str, str]]:
    """(group, path) pairs. Only files that exist are reported."""
    items: List[Tuple[str, str]] = []
    for p in sorted(glob.glob("/etc/pam.d/omarchy-lock-*")):
        items.append(("auth", p))
    items += [("access", f"{home}/.ssh/authorized_keys"), ("access", f"{home}/.ssh/config"), ("access", "/etc/ssh/sshd_config")]
    for rc in (".bashrc", ".profile", ".zshrc", ".config/fish/config.fish"):
        items.append(("startup", os.path.join(home, rc)))
    for pattern in (".config/autostart/*.desktop", ".config/systemd/user/*.service", ".config/systemd/user/*.timer"):
        items += [("startup", p) for p in sorted(glob.glob(os.path.join(home, pattern)))]
    for p in extra or []:
        items.append(("custom", os.path.expanduser(str(p))))
    return items


def plugin_fingerprint(plugin_dir: str) -> Optional[str]:
    """One hash over the plugin's own code, so a replaced lock screen is noticed."""
    files = []
    for pattern in ("*.qml", "*.js", "bin/*", "manifest.json"):
        files += sorted(glob.glob(os.path.join(plugin_dir, pattern)))
    files = [f for f in files if os.path.isfile(f) and not f.endswith((".pyc", ".json.bak"))]
    if not files:
        return None
    h = hashlib.sha256()
    for f in files:
        digest = _sha256_file(f)
        if digest:
            h.update(os.path.relpath(f, plugin_dir).encode() + b":" + digest.encode() + b"\n")
    return h.hexdigest()[:16]


def usb_devices(sysfs: str = "/sys") -> List[Dict[str, str]]:
    out: List[Dict[str, str]] = []
    for d in sorted(glob.glob(f"{sysfs}/bus/usb/devices/*")):
        base = os.path.basename(d)
        if ":" in base or base.startswith("usb"):
            continue
        vid, pid = common.read_text(os.path.join(d, "idVendor"), 8), common.read_text(os.path.join(d, "idProduct"), 8)
        if not vid or not pid:
            continue
        if (common.read_text(os.path.join(d, "bDeviceClass"), 8) or "").strip() == "09":
            continue  # hubs
        name = (common.read_text(os.path.join(d, "product"), 80) or "").strip() or "USB device"
        vendor = (common.read_text(os.path.join(d, "manufacturer"), 80) or "").strip()
        out.append({"id": f"{vid.strip()}:{pid.strip()}", "name": common.sanitize_text(f"{vendor} {name}".strip(), 60)})
    return out


def listening(run: RunFn) -> List[Dict[str, Any]]:
    return parse_ss(run(["ss", "-tlnpH"], timeout=1.5))


def established(run: RunFn) -> List[Dict[str, Any]]:
    rows = parse_ss(run(["ss", "-tnpH", "state", "established"], timeout=1.5))
    return [r for r in rows if not is_loopback(r["phost"]) and r["phost"] not in WILDCARD_HOSTS]


BRIDGE_PREFIXES = ("docker", "br-", "virbr", "veth", "lxc", "lxd", "podman", "cni", "flannel")


def bridge_hosts(run: RunFn) -> Set[str]:
    """IP addresses that live on virtual bridges (containers, VMs). Not reachable from Wi-Fi or LAN."""
    out = run(["ip", "-o", "addr", "show"], timeout=1.5) or ""
    hosts: Set[str] = set()
    for line in out.splitlines():
        f = line.split()
        if len(f) >= 4 and f[1].startswith(BRIDGE_PREFIXES):
            hosts.add(f[3].split("/")[0])
    return hosts


def exposure_scope(host: str, bridges: Optional[Set[str]] = None) -> str:
    if is_loopback(host):
        return "loopback"
    if bridges and host in bridges:
        return "bridge"
    if host in WILDCARD_HOSTS:
        return "world"
    if is_overlay(host):
        return "overlay"
    return "lan"


def snapshot_state(run: RunFn, home: str, plugin_dir: str, extra_watch: Optional[List[str]], sysfs: str = "/sys",
                   ignore: Optional[Set[str]] = None) -> Dict[str, Any]:
    ignore = set(DEFAULT_NET_IGNORE) | set(ignore or set())
    files: Dict[str, str] = {}
    groups: Dict[str, str] = {}
    for group, path in watch_list(home, plugin_dir, extra_watch):
        digest = _sha256_file(path)
        if digest:
            files[path] = digest
            groups[path] = group
    cron = run(["crontab", "-l"])
    if cron is not None:
        files["crontab"] = hashlib.sha256(cron.encode()).hexdigest()[:16]
        groups["crontab"] = "startup"
    fp = plugin_fingerprint(plugin_dir)
    if fp:
        files["plugin"] = fp
        groups["plugin"] = "lockscreen"

    wifi = ""
    out = run(["nmcli", "-t", "-f", "active,ssid,security", "dev", "wifi"], timeout=2.0)
    wifi_sec = ""
    if out:
        for line in out.splitlines():
            parts = line.split(":")
            if parts and parts[0] == "yes" and len(parts) >= 2:
                wifi, wifi_sec = common.sanitize_text(parts[1], 40), common.sanitize_text(":".join(parts[2:]), 24)
                break

    est = established(run)
    net_names: Dict[str, int] = {}
    for r in est:
        name = r["procs"][0][0] if r["procs"] else ""
        if name in ignore:
            continue
        net_names[name] = net_names.get(name, 0) + 1

    usb_info = usb_devices(sysfs)
    manifest = common.load_json_file(os.path.join(plugin_dir, "manifest.json")) or {}
    listen_rows = listening(run)
    bridges = bridge_hosts(run)
    for r in listen_rows:
        r["scope"] = exposure_scope(r["lhost"], bridges)
    exposed: Dict[str, Dict[str, Any]] = {}
    for r in listen_rows:
        scope = r["scope"]
        if scope in ("world", "lan"):
            key = f"tcp:{r['lport']}"
            exposed.setdefault(key, {"port": int(r["lport"]) if r["lport"].isdigit() else 0, "scope": scope,
                                     "proc": r["procs"][0][0] if r["procs"] else ""})
    return {
        "files": files, "fileGroups": groups,
        "usb": [d["id"] for d in usb_info], "usbInfo": usb_info, "pluginVersion": common.sanitize_text(manifest.get("version", ""), 16),
        "wifi": [wifi] if wifi else [], "wifiNow": wifi, "wifiSecurity": wifi_sec,
        "netProcs": [n for n in net_names if n], "netCounts": net_names, "established": est,
        "listening": listen_rows, "exposed": exposed, "exposedKeys": sorted(exposed.keys()),
    }


# ------------------------------------------------------------------ slow checks (cached, refreshed in background)

def slow_cache_path() -> str:
    return os.path.join(common.runtime_dir(), "proximity-lock-posture-slow.json")


SLOW_TTL = {"updates": 1800, "audit": 21600, "snapshot": 600}


def _slow_compute(run: RunFn) -> Dict[str, Any]:
    out: Dict[str, Any] = {}
    chk = run(["checkupdates"], timeout=25.0, ok_codes=(0, 2))
    if chk is not None:
        out["updates"] = {"n": len([ln for ln in chk.splitlines() if ln.strip()])}
    elif shutil.which("apt"):
        apt = run(["apt", "list", "--upgradable"], timeout=15.0)
        if apt is not None:
            out["updates"] = {"n": len([ln for ln in apt.splitlines() if "upgradable" in ln])}
    audit = run(["arch-audit"], timeout=30.0, ok_codes=(0, 1))
    if audit is not None:
        lines = [ln for ln in audit.splitlines() if ln.lower().startswith("package ")]
        out["audit"] = {"n": len(lines), "critical": sum(1 for ln in lines if "critical" in ln.lower())}
    snap = run(["snapper", "--jsonout", "-c", "root", "list"], timeout=6.0)
    if snap:
        try:
            data = json.loads(snap)
            items = next(iter(data.values())) if isinstance(data, dict) and data else []
            dates = [i.get("date", "") for i in items if isinstance(i, dict) and i.get("date")]
            if dates:
                t = time.mktime(time.strptime(max(dates)[:19], "%Y-%m-%d %H:%M:%S"))
                out["snapshot"] = {"ageH": round((time.time() - t) / 3600.0, 1)}
        except (ValueError, TypeError, StopIteration):
            pass
    return out


def refresh_slow(run: RunFn = run_cmd) -> Dict[str, Any]:
    data = _slow_compute(run)
    stamp = int(time.time())
    payload = {"t": stamp, "data": data}
    try:
        common.atomic_write_json(slow_cache_path(), payload, mode=0o600)
    except OSError:
        pass
    return payload


def read_slow(spawn: bool = True) -> Dict[str, Any]:
    cached = common.load_json_file(slow_cache_path()) or {}
    age = time.time() - float(cached.get("t", 0) or 0)
    if spawn and age > min(SLOW_TTL.values()):
        lock = os.path.join(common.runtime_dir(), "proximity-lock-posture-slow.lock")
        try:
            if not os.path.exists(lock) or time.time() - os.path.getmtime(lock) > 120:
                open(lock, "w").close()
                subprocess.Popen([sys.executable, os.path.abspath(__file__), "refresh-slow"], stdin=subprocess.DEVNULL,
                                 stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
        except OSError:
            pass
    return cached.get("data", {}) if isinstance(cached.get("data"), dict) else {}


# ------------------------------------------------------------------ the 7 categories (evaluate facts against baseline)

def check_def(run: RunFn, slow: Dict[str, Any], sysfs: str = "/sys") -> Dict[str, Any]:
    rows: List[Dict[str, str]] = []
    fw = next((u for u in ("ufw", "firewalld", "nftables") if (run(["systemctl", "is-active", u]) or "").strip() == "active"), "")
    if fw:
        rows.append(row("protection", "firewall", "Firewall", "ok", fw, "active"))
    elif shutil.which("systemctl"):
        rows.append(row("protection", "firewall", "Firewall", "warn", "", "nofw"))
    else:
        rows.append(row("protection", "firewall", "Firewall", "na"))

    src = (run(["findmnt", "-no", "SOURCE", "/"]) or "").strip().split("[")[0]
    types = run(["lsblk", "-s", "-no", "TYPE", src]) if src else None
    if types is None:
        rows.append(row("protection", "encryption", "Disk encryption", "na"))
    else:
        enc = "crypt" in types.split()
        rows.append(row("protection", "encryption", "Disk encryption", "ok" if enc else "warn", "LUKS" if enc else "", "" if enc else "unencrypted"))

    sb = next(iter(glob.glob("/sys/firmware/efi/efivars/SecureBoot-*")), "")
    sb_val: Optional[int] = None
    if sb:
        try:
            with open(sb, "rb") as f:
                sb_val = f.read()[-1]
        except (OSError, IndexError):
            sb_val = None
    # Secure Boot off is legitimate on many Linux setups, so it is information, never an alarm.
    rows.append(row("protection", "secureboot", "Secure Boot", "na" if sb_val is None else ("ok" if sb_val == 1 else "info"),
                    "", "" if sb_val is None else ("on" if sb_val == 1 else "off")))

    up = slow.get("updates")
    rows.append(row("updates", "updates", "Pending updates", "na" if up is None else ("ok" if up["n"] == 0 else "warn"),
                    "" if up is None else str(up["n"])))
    au = slow.get("audit")
    if au is None:
        rows.append(row("updates", "audit", "Known vulnerabilities in installed packages", "na", "", "missing" if not shutil.which("arch-audit") else "pending"))
    else:
        rows.append(row("updates", "audit", "Known vulnerabilities in installed packages",
                        "bad" if au.get("critical") else ("warn" if au["n"] else "ok"), str(au["n"])))
    sn = slow.get("snapshot")
    if sn is None:
        rows.append(row("recovery", "snapshot", "Latest snapshot", "na"))
    else:
        age = float(sn["ageH"])
        rows.append(row("recovery", "snapshot", "Latest snapshot", "ok" if age < 24 * 7 else "warn", f"{age:.0f} h"))
    return category("def", rows)


def check_cfg(cur: Dict[str, Any], base: Dict[str, Any]) -> Dict[str, Any]:
    rows: List[Dict[str, str]] = []
    known = base.get("files", {})
    for path in sorted(cur["files"]):
        group = cur["fileGroups"].get(path, "startup")
        label = "Lock screen files" if path == "plugin" else ("User crontab" if path == "crontab" else path)
        if path not in known:
            rows.append(row(group, path, label, "warn", "", "new"))
        elif known[path] != cur["files"][path]:
            rows.append(row(group, path, label, "bad" if path == "plugin" else "warn", "", "changed"))
        else:
            rows.append(row(group, path, label, "ok", "", "unchanged"))
    for path in sorted(set(known) - set(cur["files"])):
        rows.append(row("startup", path, path, "warn", "", "removed"))
    return category("cfg", rows)


def check_dev(cur: Dict[str, Any], base: Dict[str, Any], run: RunFn) -> Dict[str, Any]:
    rows: List[Dict[str, str]] = []
    known_usb = set(base.get("usb", []))
    for d in cur["usbInfo"]:
        rows.append(row("usb", "usb:" + d["id"], d["name"], "ok" if d["id"] in known_usb else "warn", d["id"], "known" if d["id"] in known_usb else "new"))
    if shutil.which("bluetoothctl"):
        bt = run(["bluetoothctl", "devices", "Connected"], timeout=2.0)
        names = [ln.split(" ", 2)[2] for ln in (bt or "").splitlines() if ln.startswith("Device ") and len(ln.split(" ", 2)) == 3]
        for n in names[:6]:
            rows.append(row("bluetooth", "bt:" + n, common.sanitize_text(n, 40), "ok", "", "connected"))
        if bt is not None and not names:
            rows.append(row("bluetooth", "bt:none", "Bluetooth", "ok", "", "nodev"))
    if cur["wifiNow"]:
        sec = cur["wifiSecurity"].upper()
        status = "ok"
        if not sec or sec == "--":
            status = "bad"
        elif "WEP" in sec or sec in ("WPA", "WPA1"):
            status = "warn"
        elif cur["wifiNow"] not in base.get("wifi", []):
            status = "warn"
        rows.append(row("network", "wifi", f"Wi-Fi {cur['wifiNow']}", status, "" if (not sec or sec == "--") else sec,
                        "open" if status == "bad" else ("new-network" if cur["wifiNow"] not in base.get("wifi", []) else "known")))
    if shutil.which("tailscale"):
        ts = run(["tailscale", "status", "--peers=false"], timeout=2.0)
        rows.append(row("network", "tailscale", "Tailscale", "na" if ts is None else "ok", "",
                        "" if ts is None else "connected"))
    return category("dev", rows)


def check_exp(cur: Dict[str, Any], base: Dict[str, Any]) -> Dict[str, Any]:
    rows: List[Dict[str, str]] = []
    accepted = set(base.get("exposed", []))
    if not cur["listening"] and not shutil.which("ss"):
        return category("exp", [row("world", "ss", "Open ports", "na")])
    for key in cur["exposedKeys"]:
        info = cur["exposed"][key]
        label = f"Port {info['port']}" + (f" ({info['proc']})" if info["proc"] else "")
        if key in accepted:
            rows.append(row("world", key, label, "ok", "", "accepted"))
        else:
            rows.append(row("world", key, label, "bad" if info["port"] in SENSITIVE_PORTS else "warn", "", "exposed"))
    if not cur["exposedKeys"]:
        rows.append(row("world", "noexposure", "Ports open to the network", "ok", "", "none"))
    local = sorted({r["lport"] for r in cur["listening"] if r.get("scope", exposure_scope(r["lhost"])) in ("loopback", "bridge") and r["lport"].isdigit()}, key=int)
    if local:
        rows.append(row("local_only", "loopback", "Services reachable only from this computer", "ok", ", ".join(local[:8]) + (" …" if len(local) > 8 else ""), "local"))
    return category("exp", rows)


def load_c2() -> Tuple[Set[str], bool]:
    t = common.load_json_file(common.env_path("PROXIMITY_LOCK_THREAT_FILE", "proximity-lock-threat-cache.json")) or {}
    feeds = t.get("feeds") if isinstance(t.get("feeds"), dict) else {}
    ips = {str(i) for i in (t.get("c2Ips") or []) if isinstance(i, str)}
    return ips, bool(feeds.get("feodo"))


def check_net(cur: Dict[str, Any], base: Dict[str, Any], c2: Optional[Tuple[Set[str], bool]] = None) -> Dict[str, Any]:
    rows: List[Dict[str, str]] = []
    known = set(base.get("netProcs", []))
    counts = sorted(cur["netCounts"].items(), key=lambda kv: -kv[1])
    for name, n in counts[:6]:
        label = name or "other processes"
        rows.append(row("connections", "proc:" + (name or "?"), label, "ok" if (not name or name in known) else "warn",
                        str(n), "known" if (not name or name in known) else "new"))
    ips, list_ok = c2 if c2 is not None else load_c2()
    matches = sum(1 for r in cur["established"] if r["phost"] in ips)
    if matches:
        rows.append(row("checks", "c2", "Botnet command servers", "bad", str(matches), "match"))
    elif list_ok:
        rows.append(row("checks", "c2", "Botnet command servers", "ok", f"0/{len(cur['established'])}", "clean"))
    else:
        rows.append(row("checks", "c2", "Botnet command servers", "warn", "", "unverified"))
    return category("net", rows)


def ai_processes(names: List[str], proc_root: str = "/proc") -> Dict[int, str]:
    wanted = {n.lower() for n in names}
    found: Dict[int, str] = {}
    for d in os.listdir(proc_root) if os.path.isdir(proc_root) else []:
        if not d.isdigit():
            continue
        comm = common.read_text(os.path.join(proc_root, d, "comm"), 64)
        if comm and comm.strip().lower() in wanted:
            found[int(d)] = comm.strip().lower()
    return found


def check_ai(cur: Dict[str, Any], names: List[str], proc_root: str = "/proc") -> Dict[str, Any]:
    rows: List[Dict[str, str]] = []
    procs = ai_processes(names, proc_root)
    per: Dict[str, Dict[str, Any]] = {}
    for pid, name in procs.items():
        per.setdefault(name, {"n": 0, "ports": set(), "conns": 0, "exposed": []})["n"] += 1
    for r in cur["listening"]:
        for pname, pid in r["procs"]:
            n = procs.get(pid)
            if n:
                scope = r.get("scope", exposure_scope(r["lhost"]))
                per[n]["ports"].add(r["lport"])
                if scope in ("world", "lan"):
                    per[n]["exposed"].append(r["lport"])
    for r in cur["established"]:
        for pname, pid in r["procs"]:
            n = procs.get(pid)
            if n:
                per[n]["conns"] += 1
    for name in sorted(per):
        info = per[name]
        if info["exposed"]:
            rows.append(row("running", "ai:" + name, name, "warn", ",".join(sorted(set(info["exposed"]))), "exposed"))
        else:
            rows.append(row("running", "ai:" + name, name, "ok", ",".join(sorted(info["ports"])), "local"))
    if not per:
        rows.append(row("running", "noagents", "AI agents and local models", "ok", "", "none"))
    return category("ai", rows)


def _fd_users(pattern: str, proc_root: str = "/proc") -> List[str]:
    names: Set[str] = set()
    for d in os.listdir(proc_root) if os.path.isdir(proc_root) else []:
        if not d.isdigit():
            continue
        fddir = os.path.join(proc_root, d, "fd")
        try:
            for fd in os.listdir(fddir):
                try:
                    if re.match(pattern, os.readlink(os.path.join(fddir, fd))):
                        names.add((common.read_text(os.path.join(proc_root, d, "comm"), 64) or d).strip())
                        break
                except OSError:
                    continue
        except OSError:
            continue
    return sorted(names)


def check_priv(run: RunFn, proc_root: str = "/proc") -> Dict[str, Any]:
    rows: List[Dict[str, str]] = []
    mic = run(["pactl", "list", "source-outputs"], timeout=1.5)
    if mic is None:
        rows.append(row("devices", "mic", "Microphone", "na"))
    else:
        apps = sorted({common.sanitize_text(m.group(1), 32) for m in re.finditer(r'application\.name = "([^"]+)"', mic)})
        rows.append(row("devices", "mic", "Microphone", "warn" if apps else "ok", ", ".join(apps), "busy" if apps else "free"))
    cam_users = _fd_users(r"^/dev/video\d+$", proc_root)
    cams = bool(glob.glob("/dev/video[0-9]*"))
    rows.append(row("devices", "camera", "Camera", "na" if not cams else ("warn" if cam_users else "ok"),
                    ", ".join(cam_users), "busy" if cam_users else "free"))
    dump = run(["pw-dump"], timeout=2.0)
    if dump is None:
        rows.append(row("screen", "screenshare", "Screen sharing", "na"))
    else:
        shared = "Stream/Input/Video" in dump
        rows.append(row("screen", "screenshare", "Screen sharing", "warn" if shared else "ok", "", "busy" if shared else "free"))
    return category("priv", rows)


# ------------------------------------------------------------------ orchestration

def accept_baseline(run: RunFn = run_cmd, home: Optional[str] = None, plugin_dir: Optional[str] = None,
                    extra_watch: Optional[List[str]] = None, accept_exposed: bool = True, sysfs: str = "/sys",
                    ignore: Optional[Set[str]] = None) -> Dict[str, Any]:
    home = home or os.path.expanduser("~")
    plugin_dir = plugin_dir or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    cur = snapshot_state(run, home, plugin_dir, extra_watch, sysfs, ignore)
    old = load_baseline() or {}
    keep = cur["exposedKeys"] if accept_exposed else old.get("exposed", [])
    return save_baseline(cur, keep_exposed=keep)


def acknowledge(row_id: str, run: RunFn = run_cmd, home: Optional[str] = None, plugin_dir: Optional[str] = None,
                extra_watch: Optional[List[str]] = None, sysfs: str = "/sys",
                ignore: Optional[Set[str]] = None) -> Dict[str, Any]:
    """The owner has seen one alert and accepts it: that single item becomes part of the learned 'normal'.

    Only the named item changes. Everything else stays flagged. The caller journals the decision.
    """
    home = home or os.path.expanduser("~")
    plugin_dir = plugin_dir or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    cur = snapshot_state(run, home, plugin_dir, extra_watch, sysfs, ignore)
    base = load_baseline()
    if base is None:
        save_baseline(cur, keep_exposed=[])
        return {"ok": True, "kind": "baseline-created"}
    rid = str(row_id)
    kind = ""
    if rid.startswith("tcp:") and rid in cur["exposed"]:
        base["exposed"] = sorted(set(base.get("exposed", [])) | {rid})
        kind = "exposed-port"
    elif rid.startswith("usb:"):
        base["usb"] = sorted(set(base.get("usb", [])) | {rid[4:]})
        kind = "usb"
    elif rid.startswith("proc:") and rid[5:] and rid[5:] != "?":
        base["netProcs"] = sorted(set(base.get("netProcs", [])) | {rid[5:]})
        kind = "program"
    elif rid == "wifi" and cur["wifiNow"]:
        base["wifi"] = sorted(set(base.get("wifi", [])) | {cur["wifiNow"]})
        kind = "wifi"
    elif rid in cur["files"]:
        base.setdefault("files", {})[rid] = cur["files"][rid]
        if rid == "plugin":
            base["pluginVersion"] = cur.get("pluginVersion", "")
        kind = "file"
    elif rid in base.get("files", {}):
        del base["files"][rid]          # a watched file that was removed
        kind = "file-removed"
    else:
        return {"ok": False, "kind": "", "reason": "unknown-item"}
    common.atomic_write_json(baseline_path(), base, mode=0o600)
    return {"ok": True, "kind": kind}


def acknowledge_sector(cat_id: str, run: RunFn = run_cmd, home: Optional[str] = None, plugin_dir: Optional[str] = None,
                       extra_watch: Optional[List[str]] = None, sysfs: str = "/sys",
                       ignore: Optional[Set[str]] = None) -> Dict[str, Any]:
    """Accept every current alert of one sector at once (the sector's 'seen all' button)."""
    home = home or os.path.expanduser("~")
    plugin_dir = plugin_dir or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    cur = snapshot_state(run, home, plugin_dir, extra_watch, sysfs, ignore)
    base = load_baseline()
    if base is None:
        save_baseline(cur, keep_exposed=[])
        return {"ok": True, "count": 0}
    n = 0
    if cat_id == "cfg":
        n = sum(1 for k, v in cur["files"].items() if base.get("files", {}).get(k) != v) + sum(1 for k in base.get("files", {}) if k not in cur["files"])
        base["files"] = dict(cur["files"])
        base["pluginVersion"] = cur.get("pluginVersion", base.get("pluginVersion", ""))
    elif cat_id == "dev":
        n = len(set(cur["usb"]) - set(base.get("usb", []))) + len(set(cur["wifi"]) - set(base.get("wifi", [])))
        base["usb"] = sorted(set(base.get("usb", [])) | set(cur["usb"]))
        base["wifi"] = sorted(set(base.get("wifi", [])) | set(cur["wifi"]))
    elif cat_id == "exp":
        n = len(set(cur["exposedKeys"]) - set(base.get("exposed", [])))
        base["exposed"] = sorted(set(base.get("exposed", [])) | set(cur["exposedKeys"]))
    elif cat_id == "net":
        n = len(set(cur["netProcs"]) - set(base.get("netProcs", [])))
        base["netProcs"] = sorted(set(base.get("netProcs", [])) | set(cur["netProcs"]))
    else:
        return {"ok": False, "count": 0, "reason": "not-acknowledgeable"}
    common.atomic_write_json(baseline_path(), base, mode=0o600)
    return {"ok": True, "count": n}


def collect_posture(settings: Optional[Dict[str, Any]] = None, run: RunFn = run_cmd, home: Optional[str] = None,
                    plugin_dir: Optional[str] = None, spawn_slow: bool = True, sysfs: str = "/sys",
                    proc_root: str = "/proc") -> Dict[str, Any]:
    settings = settings or {}
    home = home or os.path.expanduser("~")
    plugin_dir = plugin_dir or os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    enabled = [c for c in (settings.get("postureCategories") or CATEGORY_IDS) if c in CATEGORY_IDS]
    ai_names = [str(n) for n in (settings.get("aiProcessNames") or DEFAULT_AI_NAMES)]

    cur = snapshot_state(run, home, plugin_dir, settings.get("watchExtraFiles") or [], sysfs,
                         {str(n) for n in (settings.get("netIgnoreProcesses") or [])})
    base = load_baseline()
    learned = False
    if base is None:
        base = save_baseline(cur, keep_exposed=[])
        learned = True

    if (not learned and cur.get("pluginVersion") and base.get("pluginVersion") != cur["pluginVersion"]
            and "plugin" in cur["files"]):
        base["files"]["plugin"] = cur["files"]["plugin"]
        base["pluginVersion"] = cur["pluginVersion"]
        common.atomic_write_json(baseline_path(), base, mode=0o600)

    builders: Dict[str, Callable[[], Dict[str, Any]]] = {
        "def": lambda: check_def(run, read_slow(spawn_slow), sysfs),
        "cfg": lambda: check_cfg(cur, base),
        "dev": lambda: check_dev(cur, base, run),
        "exp": lambda: check_exp(cur, base),
        "net": lambda: check_net(cur, base),
        "ai": lambda: check_ai(cur, ai_names, proc_root),
        "priv": lambda: check_priv(run, proc_root),
    }
    cats: List[Dict[str, Any]] = []
    for cid in CATEGORY_IDS:
        if cid not in enabled:
            continue
        try:
            cats.append(builders[cid]())
        except Exception as exc:  # one broken check must never break the lock screen
            cats.append({"id": cid, "status": "unknown", "counts": {}, "rows": [row("error", "error", "Check failed", "unknown", type(exc).__name__)]})

    return {
        "schema": SCHEMA,
        "generatedAt": int(time.time() * 1000),
        "baselineLearned": learned,
        "baselineAt": int(base.get("createdAt", 0)),
        "profile": detect_profile(sysfs),
        "vitals": collect_vitals(run, sysfs),
        "categories": cats,
    }


def _main(argv: List[str]) -> int:
    cmd = argv[1] if len(argv) > 1 else "posture"
    if cmd == "refresh-slow":
        try:
            refresh_slow()
        finally:
            try:
                os.unlink(os.path.join(common.runtime_dir(), "proximity-lock-posture-slow.lock"))
            except OSError:
                pass
        return 0
    if cmd == "posture":
        print(json.dumps(collect_posture(), ensure_ascii=False))
        return 0
    sys.stderr.write("Usage: proximity_posture.py [posture|refresh-slow]\n")
    return 1


if __name__ == "__main__":
    sys.exit(_main(sys.argv))
