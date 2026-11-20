#!/usr/bin/env python3
"""Tests for the posture engine, the event journal and the evidence (photo) module."""

import importlib.machinery
import importlib.util
import json
import os
import stat
import subprocess
import sys
import tempfile
import unittest

ROOT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BIN_DIR = os.path.join(ROOT_DIR, "bin")
sys.path.insert(0, BIN_DIR)

import proximity_evidence as ev  # noqa: E402
import proximity_journal as jr  # noqa: E402
import proximity_posture as pp  # noqa: E402

BT_BIN = os.path.join(BIN_DIR, "proximity-lock-bt")


def fake_run(mapping=None, default=None):
    """Return a run() that answers from {tuple(args): stdout}; unknown commands behave as 'missing'."""
    calls = []

    def run(args, timeout=1.5, ok_codes=(0,)):
        calls.append(tuple(args))
        return (mapping or {}).get(tuple(args), default)

    run.calls = calls
    return run


def slurp(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def spit(path, text):
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def write(path, text="x"):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


LISTEN = (
    'LISTEN 0 4096 0.0.0.0:443 0.0.0.0:* users:(("docker-proxy",pid=2916,fd=7))\n'
    'LISTEN 0 80 0.0.0.0:3306 0.0.0.0:* users:(("mariadbd",pid=1188,fd=108))\n'
    'LISTEN 0 4096 127.0.0.1:11434 0.0.0.0:* users:(("ollama",pid=900,fd=3))\n'
    'LISTEN 0 4096 [::1]:631 [::]:*\n'
    'LISTEN 0 4096 100.111.217.72%tailscale0:58107 0.0.0.0:*\n'
)
ESTAB = (
    "0 0 192.168.10.176:41234 142.250.1.1:443 users:((\"vivaldi-bin\",pid=10,fd=5))\n"
    "0 0 192.168.10.176:41235 142.250.1.2:443 users:((\"vivaldi-bin\",pid=10,fd=6))\n"
    "0 0 192.168.10.176:41236 160.79.104.10:443 users:((\"claude\",pid=11,fd=7))\n"
    "0 0 192.168.10.176:41237 185.1.2.3:443 users:((\"newthing\",pid=12,fd=7))\n"
    "0 0 127.0.0.1:5000 127.0.0.1:41000 users:((\"python\",pid=13,fd=7))\n"
)


class TestParsing(unittest.TestCase):
    def test_parse_ss_with_and_without_state_column(self):
        rows = pp.parse_ss(LISTEN)
        self.assertEqual(rows[0]["lport"], "443")
        self.assertEqual(rows[0]["procs"], [("docker-proxy", 2916)])
        self.assertEqual(rows[3]["lhost"], "::1")
        self.assertEqual(rows[4]["lhost"], "100.111.217.72")
        est = pp.parse_ss(ESTAB)
        self.assertEqual(est[0]["phost"], "142.250.1.1")
        self.assertEqual(est[0]["procs"][0][0], "vivaldi-bin")

    def test_exposure_scope(self):
        self.assertEqual(pp.exposure_scope("127.0.0.1"), "loopback")
        self.assertEqual(pp.exposure_scope("::1"), "loopback")
        self.assertEqual(pp.exposure_scope("0.0.0.0"), "world")
        self.assertEqual(pp.exposure_scope("*"), "world")
        self.assertEqual(pp.exposure_scope("100.111.217.72"), "overlay")
        self.assertEqual(pp.exposure_scope("192.168.10.5"), "lan")
        self.assertEqual(pp.exposure_scope("172.17.0.1", {"172.17.0.1"}), "bridge")

    def test_docker_bridge_is_not_network_exposure(self):
        ip = "2: docker0    inet 172.17.0.1/16 brd 172.17.255.255 scope global docker0\n3: wlp4s0    inet 192.168.10.176/24 scope global wlp4s0\n"
        run = fake_run({("ip", "-o", "addr", "show"): ip,
                        ("ss", "-tlnpH"): "LISTEN 0 4096 172.17.0.1:53 0.0.0.0:*\nLISTEN 0 4096 192.168.10.176:8080 0.0.0.0:*\n"})
        with tempfile.TemporaryDirectory() as home:
            cur = pp.snapshot_state(run, home, home, [], sysfs=home)
        self.assertEqual(cur["exposedKeys"], ["tcp:8080"], "only the Wi-Fi address counts as exposed")

    def test_established_excludes_loopback(self):
        run = fake_run({("ss", "-tnpH", "state", "established"): ESTAB})
        self.assertEqual(len(pp.established(run)), 4)


class TestExposureAndTraffic(unittest.TestCase):
    def cur(self):
        run = fake_run({("ss", "-tlnpH"): LISTEN, ("ss", "-tnpH", "state", "established"): ESTAB})
        with tempfile.TemporaryDirectory() as home:
            return pp.snapshot_state(run, home, home, [], sysfs=home)

    def test_unaccepted_exposure_is_flagged_and_sensitive_ports_are_red(self):
        cat = pp.check_exp(self.cur(), {"exposed": []})
        by_id = {r["id"]: r for r in cat["rows"]}
        self.assertEqual(by_id["tcp:443"]["status"], "warn")
        self.assertEqual(by_id["tcp:3306"]["status"], "bad")
        self.assertEqual(cat["status"], "bad")
        self.assertIn("loopback", by_id)
        self.assertNotIn("tcp:58107", by_id, "overlay (Tailscale) addresses are not 'exposed to the network'")

    def test_accepted_exposure_is_ok(self):
        cat = pp.check_exp(self.cur(), {"exposed": ["tcp:443", "tcp:3306"]})
        self.assertEqual(cat["status"], "ok")

    def test_own_package_checks_do_not_alarm(self):
        run = fake_run({("ss", "-tnpH", "state", "established"): ESTAB + '0 0 192.168.10.176:5 9.9.9.9:443 users:(("pacman",pid=99,fd=3))\n'})
        with tempfile.TemporaryDirectory() as home:
            cur = pp.snapshot_state(run, home, home, [], sysfs=home)
            self.assertNotIn("pacman", cur["netProcs"])
            cur2 = pp.snapshot_state(run, home, home, [], sysfs=home, ignore={"newthing"})
            self.assertNotIn("newthing", cur2["netProcs"])
        self.assertEqual(len(cur["established"]), 5, "ignored programs are still checked against the botnet list")

    def test_traffic_flags_new_programs_and_c2(self):
        cur = self.cur()
        cat = pp.check_net(cur, {"netProcs": ["vivaldi-bin", "claude"]}, c2=(set(), True))
        st = {r["id"]: r["status"] for r in cat["rows"]}
        self.assertEqual(st["proc:vivaldi-bin"], "ok")
        self.assertEqual(st["proc:newthing"], "warn")
        self.assertEqual(st["c2"], "ok")
        bad = pp.check_net(cur, {"netProcs": ["vivaldi-bin", "claude", "newthing"]}, c2=({"185.1.2.3"}, True))
        self.assertEqual({r["id"]: r["status"] for r in bad["rows"]}["c2"], "bad")
        unknown = pp.check_net(cur, {"netProcs": []}, c2=(set(), False))
        self.assertEqual({r["id"]: r["status"] for r in unknown["rows"]}["c2"], "warn",
                         "without a blocklist we must say 'not verified', never 'clean'")


class TestBaselineAndConfig(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        t = self.tmp.name
        self.home, self.plugin, self.sys = os.path.join(t, "home"), os.path.join(t, "plugin"), os.path.join(t, "sys")
        write(os.path.join(self.home, ".bashrc"), "alias a=b\n")
        write(os.path.join(self.home, ".ssh", "authorized_keys"), "ssh-ed25519 AAA\n")
        write(os.path.join(self.plugin, "manifest.json"), json.dumps({"version": "1.0.0"}))
        write(os.path.join(self.plugin, "Service.qml"), "// lock\n")
        d = os.path.join(self.sys, "bus", "usb", "devices", "1-1")
        for name, val in (("idVendor", "1050"), ("idProduct", "0407"), ("product", "YubiKey"), ("manufacturer", "Yubico"), ("bDeviceClass", "00")):
            write(os.path.join(d, name), val + "\n")
        os.environ["PROXIMITY_LOCK_BASELINE_FILE"] = os.path.join(t, "baseline.json")
        self.run = fake_run({("ss", "-tlnpH"): LISTEN, ("ss", "-tnpH", "state", "established"): ESTAB})

    def tearDown(self):
        os.environ.pop("PROXIMITY_LOCK_BASELINE_FILE", None)
        self.tmp.cleanup()

    def posture(self):
        return pp.collect_posture({}, run=self.run, home=self.home, plugin_dir=self.plugin, spawn_slow=False,
                                  sysfs=self.sys, proc_root=os.path.join(self.tmp.name, "noproc"))

    def cat(self, data, cid):
        return next(c for c in data["categories"] if c["id"] == cid)

    def test_first_run_learns_baseline_with_0600_and_nothing_alarms_except_exposure(self):
        data = self.posture()
        self.assertTrue(data["baselineLearned"])
        path = os.environ["PROXIMITY_LOCK_BASELINE_FILE"]
        self.assertEqual(stat.S_IMODE(os.stat(path).st_mode), 0o600)
        self.assertEqual(self.cat(data, "cfg")["status"], "ok")
        self.assertEqual(self.cat(data, "dev")["status"], "ok")
        self.assertEqual(self.cat(data, "exp")["status"], "bad", "exposure is never silently normal")
        self.assertFalse(self.posture()["baselineLearned"])

    def test_changed_file_and_new_usb_are_flagged_then_accepted(self):
        self.posture()
        write(os.path.join(self.home, ".ssh", "authorized_keys"), "ssh-ed25519 AAA\nssh-rsa ATTACKER\n")
        d = os.path.join(self.sys, "bus", "usb", "devices", "1-2")
        for name, val in (("idVendor", "0951"), ("idProduct", "1666"), ("product", "DataTraveler"), ("manufacturer", "Kingston"), ("bDeviceClass", "00")):
            write(os.path.join(d, name), val + "\n")
        data = self.posture()
        cfg = {r["id"]: r for r in self.cat(data, "cfg")["rows"]}
        self.assertEqual(cfg[os.path.join(self.home, ".ssh", "authorized_keys")]["status"], "warn")
        dev = {r["id"]: r for r in self.cat(data, "dev")["rows"]}
        self.assertEqual(dev["usb:0951:1666"]["status"], "warn")
        self.assertEqual(dev["usb:1050:0407"]["status"], "ok")
        pp.accept_baseline(self.run, self.home, self.plugin, sysfs=self.sys)
        after = self.posture()
        cfg2 = {r["id"]: r for r in self.cat(after, "cfg")["rows"]}
        self.assertEqual(cfg2[os.path.join(self.home, ".ssh", "authorized_keys")]["status"], "ok")
        dev2 = {r["id"]: r for r in self.cat(after, "dev")["rows"]}
        self.assertEqual(dev2["usb:0951:1666"]["status"], "ok", "accepting the baseline trusts the new device")

    def test_acknowledging_one_alert_clears_only_that_alert(self):
        self.posture()
        key = os.path.join(self.home, ".ssh", "authorized_keys")
        bashrc = os.path.join(self.home, ".bashrc")
        write(key, "ssh-ed25519 AAA\nssh-rsa ATTACKER\n")
        write(bashrc, "alias evil=curl\n")
        d = os.path.join(self.sys, "bus", "usb", "devices", "1-2")
        for name, val in (("idVendor", "0951"), ("idProduct", "1666"), ("product", "DataTraveler"), ("manufacturer", "Kingston"), ("bDeviceClass", "00")):
            write(os.path.join(d, name), val + "\n")
        before = self.posture()
        self.assertEqual({r["id"]: r["status"] for r in self.cat(before, "cfg")["rows"]}[key], "warn")
        res = pp.acknowledge(key, self.run, self.home, self.plugin, sysfs=self.sys)
        self.assertEqual((res["ok"], res["kind"]), (True, "file"))
        after = self.posture()
        cfg = {r["id"]: r["status"] for r in self.cat(after, "cfg")["rows"]}
        self.assertEqual(cfg[key], "ok", "the acknowledged file is normal now")
        self.assertEqual(cfg[bashrc], "warn", "the other changed file is still flagged")
        self.assertEqual({r["id"]: r["status"] for r in self.cat(after, "dev")["rows"]}["usb:0951:1666"], "warn")
        res = pp.acknowledge("usb:0951:1666", self.run, self.home, self.plugin, sysfs=self.sys)
        self.assertEqual(res["kind"], "usb")
        self.assertEqual({r["id"]: r["status"] for r in self.cat(self.posture(), "dev")["rows"]}["usb:0951:1666"], "ok")

    def test_acknowledging_a_whole_sector(self):
        self.posture()
        write(os.path.join(self.home, ".ssh", "authorized_keys"), "changed\n")
        write(os.path.join(self.home, ".bashrc"), "changed\n")
        res = pp.acknowledge_sector("cfg", self.run, self.home, self.plugin, sysfs=self.sys)
        self.assertEqual((res["ok"], res["count"]), (True, 2))
        self.assertEqual(self.cat(self.posture(), "cfg")["status"], "ok")
        self.assertEqual(self.cat(self.posture(), "exp")["status"], "bad", "other sectors are untouched")
        self.assertFalse(pp.acknowledge_sector("ai", self.run, self.home, self.plugin, sysfs=self.sys)["ok"])

    def test_acknowledging_ports_programs_and_unknown_items(self):
        self.posture()
        res = pp.acknowledge("tcp:3306", self.run, self.home, self.plugin, sysfs=self.sys)
        self.assertEqual(res["kind"], "exposed-port")
        exp = {r["id"]: r["status"] for r in self.cat(self.posture(), "exp")["rows"]}
        self.assertEqual(exp["tcp:3306"], "ok")
        self.assertIn(exp["tcp:443"], ("warn", "bad"), "only the named port was accepted")
        self.assertEqual(pp.acknowledge("proc:newthing", self.run, self.home, self.plugin, sysfs=self.sys)["kind"], "program")
        self.assertFalse(pp.acknowledge("nonsense", self.run, self.home, self.plugin, sysfs=self.sys)["ok"])
        self.assertFalse(pp.acknowledge("proc:?", self.run, self.home, self.plugin, sysfs=self.sys)["ok"])

    def test_lock_code_change_is_red_unless_the_version_changed(self):
        self.posture()
        write(os.path.join(self.plugin, "Service.qml"), "// replaced by an attacker\n")
        row = {r["id"]: r for r in self.cat(self.posture(), "cfg")["rows"]}["plugin"]
        self.assertEqual(row["status"], "bad")
        write(os.path.join(self.plugin, "manifest.json"), json.dumps({"version": "1.1.0"}))
        row = {r["id"]: r for r in self.cat(self.posture(), "cfg")["rows"]}["plugin"]
        self.assertEqual(row["status"], "ok", "a legitimate update (new version) is learned automatically")

    def test_everything_missing_degrades_to_na_not_to_errors(self):
        os.environ["PROXIMITY_LOCK_BASELINE_FILE"] = os.path.join(self.tmp.name, "b2.json")
        data = pp.collect_posture({}, run=fake_run(default=None), home=self.home, plugin_dir=self.plugin,
                                  spawn_slow=False, sysfs=os.path.join(self.tmp.name, "emptysys"),
                                  proc_root=os.path.join(self.tmp.name, "noproc"))
        self.assertEqual(len(data["categories"]), 7)
        for c in data["categories"]:
            self.assertNotEqual(c["status"], "unknown", c)
        self.assertEqual(self.cat(data, "dev")["status"], "na", "no USB and no Wi-Fi: nothing to evaluate")
        self.assertEqual(data["vitals"]["gpus"], [])
        self.assertIsNone(data["vitals"]["battery"])

    def test_disabled_categories_are_skipped(self):
        data = pp.collect_posture({"postureCategories": ["def", "net"]}, run=self.run, home=self.home, plugin_dir=self.plugin,
                                  spawn_slow=False, sysfs=self.sys, proc_root=os.path.join(self.tmp.name, "noproc"))
        self.assertEqual([c["id"] for c in data["categories"]], ["def", "net"])


class TestAiAndPrivacy(unittest.TestCase):
    def test_ai_agents_local_vs_exposed(self):
        with tempfile.TemporaryDirectory() as root:
            for pid, comm in ((900, "ollama"), (901, "claude"), (902, "bash")):
                write(os.path.join(root, str(pid), "comm"), comm + "\n")
            cur = {"listening": pp.parse_ss(LISTEN + 'LISTEN 0 1 0.0.0.0:8888 0.0.0.0:* users:(("claude",pid=901,fd=3))\n'),
                   "established": pp.parse_ss("0 0 1.1.1.1:1 2.2.2.2:443 users:((\"claude\",pid=901,fd=1))\n")}
            cat = pp.check_ai(cur, pp.DEFAULT_AI_NAMES, root)
            st = {r["id"]: r for r in cat["rows"]}
            self.assertEqual(st["ai:ollama"]["status"], "ok")
            self.assertEqual(st["ai:claude"]["status"], "warn")
            self.assertNotIn("ai:bash", st)

    def test_ai_custom_names(self):
        with tempfile.TemporaryDirectory() as root:
            write(os.path.join(root, "5", "comm"), "myagent\n")
            cat = pp.check_ai({"listening": [], "established": []}, ["myagent"], root)
            self.assertEqual(cat["rows"][0]["id"], "ai:myagent")

    def test_privacy_microphone_and_screen_share(self):
        run = fake_run({
            ("pactl", "list", "source-outputs"): 'Source Output #1\n\tProperties:\n\t\tapplication.name = "zoom"\n',
            ("pw-dump",): '[{"info":{"props":{"media.class":"Stream/Input/Video"}}}]',
        })
        with tempfile.TemporaryDirectory() as root:
            rows = {r["id"]: r for r in pp.check_priv(run, root)["rows"]}
        self.assertEqual(rows["mic"]["status"], "warn")
        self.assertIn("zoom", rows["mic"]["value"])
        self.assertEqual(rows["screenshare"]["status"], "warn")

    def test_privacy_without_tools_is_na(self):
        with tempfile.TemporaryDirectory() as root:
            rows = {r["id"]: r for r in pp.check_priv(fake_run(default=None), root)["rows"]}
        self.assertEqual(rows["mic"]["status"], "na")


class TestVitals(unittest.TestCase):
    def test_sleeping_nvidia_gpu_is_not_woken(self):
        with tempfile.TemporaryDirectory() as sysfs:
            dev = os.path.join(sysfs, "class", "drm", "card1", "device")
            write(os.path.join(dev, "vendor"), "0x10de\n")
            write(os.path.join(dev, "power", "runtime_status"), "suspended\n")
            run = fake_run(default="NVIDIA,40,10,100,6000,5.0")
            gpus = pp.collect_gpus(run, sysfs)
            self.assertEqual(gpus[0]["state"], "sleeping")
            self.assertFalse([c for c in run.calls if c and c[0] == "nvidia-smi"], "nvidia-smi would wake the GPU and drain the battery")

    def test_active_nvidia_and_amd_gpus(self):
        pp._nvidia_cache.update(t=0.0, v={})
        with tempfile.TemporaryDirectory() as sysfs:
            nv = os.path.join(sysfs, "class", "drm", "card1", "device")
            write(os.path.join(nv, "vendor"), "0x10de\n")
            write(os.path.join(nv, "power", "runtime_status"), "active\n")
            amd = os.path.join(sysfs, "class", "drm", "card0", "device")
            write(os.path.join(amd, "vendor"), "0x1002\n")
            write(os.path.join(amd, "gpu_busy_percent"), "7\n")
            write(os.path.join(amd, "hwmon", "hwmon3", "temp1_input"), "49000\n")
            run = fake_run({("nvidia-smi", "--query-gpu=name,temperature.gpu,utilization.gpu,memory.used,memory.total,power.draw",
                             "--format=csv,noheader,nounits"): "NVIDIA GeForce RTX 4050 Laptop GPU, 42, 36, 77, 6141, 7.95\n"})
            g = {x["vendor"]: x for x in pp.collect_gpus(run, sysfs)}
            self.assertEqual(g["nvidia"]["tempC"], 42.0)
            self.assertEqual(g["nvidia"]["pct"], 36.0)
            self.assertEqual(g["amd"]["pct"], 7)
            self.assertEqual(g["amd"]["tempC"], 49)
        pp._nvidia_cache.update(t=0.0, v={})

    def test_disks_and_battery(self):
        with tempfile.TemporaryDirectory() as sysfs:
            write(os.path.join(sysfs, "class", "nvme", "nvme0", "model"), "Samsung SSD 980\n")
            write(os.path.join(sysfs, "class", "nvme", "nvme0", "hwmon2", "temp1_input"), "39850\n")
            write(os.path.join(sysfs, "class", "power_supply", "BAT0", "capacity"), "87\n")
            write(os.path.join(sysfs, "class", "power_supply", "BAT0", "status"), "Discharging\n")
            write(os.path.join(sysfs, "class", "power_supply", "BAT0", "power_now"), "9500000\n")
            v = pp.collect_vitals(fake_run(default=None), sysfs)
            self.assertEqual(v["disks"][0]["tempC"], 40)
            self.assertEqual(v["battery"]["pct"], 87)
            self.assertEqual(v["battery"]["watts"], 9.5)

    def test_no_battery_no_gpu_no_disks(self):
        with tempfile.TemporaryDirectory() as sysfs:
            v = pp.collect_vitals(fake_run(default=None), sysfs)
            self.assertEqual((v["gpus"], v["disks"], v["battery"]), ([], [], None))


class TestJournal(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.path = os.path.join(self.tmp.name, "journal.jsonl")
        os.environ["PROXIMITY_LOCK_JOURNAL_FILE"] = self.path

    def tearDown(self):
        os.environ.pop("PROXIMITY_LOCK_JOURNAL_FILE", None)
        self.tmp.cleanup()

    def fill(self, n=5):
        for i in range(n):
            jr.append_event("test", {"i": i}, now=1_700_000_000 + i)

    def test_chain_is_valid_and_file_is_0600(self):
        self.fill()
        v = jr.verify()
        self.assertTrue(v["ok"])
        self.assertEqual(v["events"], 5)
        self.assertEqual(stat.S_IMODE(os.stat(self.path).st_mode), 0o600)
        self.assertEqual(jr.read_events(2)[0]["data"]["i"], 4, "newest first")

    def test_edit_removal_and_truncated_start_are_detected(self):
        self.fill()
        lines = slurp(self.path).splitlines()
        edited = lines[:]
        edited[2] = edited[2].replace('"i":2', '"i":99')
        spit(self.path, "\n".join(edited) + "\n")
        self.assertFalse(jr.verify()["ok"])
        spit(self.path, "\n".join(lines[:2] + lines[3:]) + "\n")
        self.assertFalse(jr.verify()["ok"])
        spit(self.path, "\n".join(lines[1:]) + "\n")
        r = jr.verify()
        self.assertFalse(r["ok"])
        self.assertIn("start", r["reason"])

    def test_rotation_keeps_a_valid_chain(self):
        old = jr.MAX_LINES
        jr.MAX_LINES = 4
        try:
            self.fill(6)
        finally:
            jr.MAX_LINES = old
        self.assertTrue(os.path.exists(self.path + ".1"))
        self.assertTrue(jr.verify()["ok"])
        self.assertEqual(jr.read_events(10)[-1]["type"], "rotated")

    def test_data_is_sanitized_and_bounded(self):
        e = jr.append_event("x\x00y", {"a": "line\nbreak" + "z" * 500, "n": 5, "l": ["a"] * 50})
        self.assertNotIn("\x00", e["type"])
        self.assertLessEqual(len(e["data"]["a"]), 160)
        self.assertEqual(len(e["data"]["l"]), 20)


class TestEvidence(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        os.environ["PROXIMITY_LOCK_EVIDENCE_DIR"] = os.path.join(self.tmp.name, "ev")
        self._d, self._c = ev.detect_backend, ev.list_cameras
        self.cam = os.path.join(self.tmp.name, "video0")
        open(self.cam, "w").close()

    def tearDown(self):
        ev.detect_backend, ev.list_cameras = self._d, self._c
        os.environ.pop("PROXIMITY_LOCK_EVIDENCE_DIR", None)
        self.tmp.cleanup()

    def runner(self, ok=True, size=2048):
        def run(cmd, **kw):
            if ok:
                with open(cmd[-1], "wb") as f:
                    f.write(b"\xff\xd8" + b"0" * size)
            return subprocess.CompletedProcess(cmd, 0 if ok else 1, "", "")
        return run

    def test_success_permissions_and_name(self):
        ev.detect_backend = lambda: "ffmpeg"
        r = ev.capture_photo(self.cam, runner=self.runner(), now=1_700_000_000)
        self.assertTrue(r["ok"], r)
        d = os.environ["PROXIMITY_LOCK_EVIDENCE_DIR"]
        self.assertEqual(stat.S_IMODE(os.stat(d).st_mode), 0o700)
        self.assertEqual(stat.S_IMODE(os.stat(os.path.join(d, r["file"])).st_mode), 0o600)

    def test_reasons_are_stable_codes(self):
        ev.detect_backend = lambda: None
        self.assertEqual(ev.capture_photo(self.cam)["reason"], "no-capture-tool")
        ev.detect_backend = lambda: "ffmpeg"
        self.assertEqual(ev.capture_photo(os.path.join(self.tmp.name, "nope"))["reason"], "no-camera")
        r = ev.capture_photo(self.cam, runner=self.runner(ok=False))
        self.assertEqual(r["reason"], "capture-failed")
        self.assertEqual(os.listdir(os.environ["PROXIMITY_LOCK_EVIDENCE_DIR"]), [], "failed captures leave no file behind")
        r = ev.capture_photo(self.cam, runner=self.runner(size=10))
        self.assertFalse(r["ok"])

    def test_info_reports_tool_and_camera_without_taking_a_picture(self):
        ev.detect_backend = lambda: "ffmpeg"
        ev.list_cameras = lambda: ["/dev/video0"]
        info = ev.info()
        self.assertEqual(info["tool"], "ffmpeg")
        self.assertEqual(set(info), {"tool", "cameras", "device"})
        ev.detect_backend = lambda: None
        self.assertEqual(ev.info()["tool"], "")

    def test_prune_keeps_only_the_newest(self):
        d = os.environ["PROXIMITY_LOCK_EVIDENCE_DIR"]
        os.makedirs(d)
        for i in range(8):
            open(os.path.join(d, f"2026010{i}-000000.jpg"), "w").close()
        ev.prune(d, keep=3)
        self.assertEqual(len(os.listdir(d)), 3)


class TestMasking(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        loader = importlib.machinery.SourceFileLoader("proximity_lock_bt_mask", BT_BIN)
        spec = importlib.util.spec_from_loader("proximity_lock_bt_mask", loader)
        cls.bt = importlib.util.module_from_spec(spec)
        loader.exec_module(cls.bt)


class TestCli(unittest.TestCase):
    def env(self, tmp):
        env = dict(os.environ)
        for k, f in (("PROXIMITY_LOCK_SETTINGS_FILE", "s.json"), ("PROXIMITY_LOCK_INTRUDERS_FILE", "i.json"),
                     ("PROXIMITY_LOCK_JOURNAL_FILE", "j.jsonl"), ("PROXIMITY_LOCK_DEVICE_FILE", "d.json"),
                     ("PROXIMITY_LOCK_BASELINE_FILE", "b.json"), ("PROXIMITY_LOCK_EVIDENCE_DIR", "ev")):
            env[k] = os.path.join(tmp, f)
        env["XDG_RUNTIME_DIR"] = tmp
        env["XDG_CONFIG_HOME"] = os.path.join(tmp, "cfg")
        env["HOME"] = tmp
        return env

    def call(self, env, *args, **kw):
        return subprocess.run([BT_BIN, *args], env=env, capture_output=True, text=True, timeout=60, **kw)

    def test_a_password_can_never_reach_the_helper_or_the_disk(self):
        """Marketplace review (2026-11-20): the typed password must stay inside the PAM flow."""
        secret = "SuperSecret-Typo-123"
        with tempfile.TemporaryDirectory() as tmp:
            env = self.env(tmp)
            env["PROXIMITY_LOCK_ATTEMPT"] = secret  # the old channel: must be ignored completely
            self.assertEqual(self.call(env, "log-intruder", secret, "away").returncode, 0)
            self.assertEqual(self.call(env, "log-intruder", "-", "present").returncode, 0)
            self.assertEqual(self.call(env, "log-intruder", "3", "present").returncode, 0)
            for path in (env["PROXIMITY_LOCK_INTRUDERS_FILE"], env["PROXIMITY_LOCK_JOURNAL_FILE"]):
                raw = slurp(path)
                self.assertNotIn(secret, raw)
                self.assertNotIn("Su******", raw)
                self.assertNotIn('"password"', raw)
            entries = json.loads(slurp(env["PROXIMITY_LOCK_INTRUDERS_FILE"]))["entries"]
            self.assertEqual([e["attempt"] for e in entries], [3, 0, 0])
            self.assertEqual(set(entries[0]), {"id", "timestamp", "timeShort", "dateShort", "attempt", "deviceState", "photo"} - {"photo"})
            self.assertTrue(json.loads(self.call(env, "journal-verify").stdout)["ok"])

    def test_old_entries_with_a_password_are_scrubbed_from_disk(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = self.env(tmp)
            with open(env["PROXIMITY_LOCK_INTRUDERS_FILE"], "w", encoding="utf-8") as fh:
                json.dump({"version": 1, "entries": [{"id": 1, "timestamp": "2026-11-01 10:00:00", "timeShort": "10:00:00",
                           "dateShort": "01.11.2026", "password": "OldSecret99", "masked": "Ol******", "stored": "full",
                           "deviceState": "away"}]}, fh)
            st = json.loads(self.call(env, "status").stdout)
            self.assertEqual(len(st["intruders"]), 1)
            self.assertNotIn("password", st["intruders"][0])
            raw = slurp(env["PROXIMITY_LOCK_INTRUDERS_FILE"])
            self.assertNotIn("OldSecret99", raw)
            self.assertNotIn("Ol******", raw)

    def test_removed_password_settings_are_dropped(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = self.env(tmp)
            st = json.loads(self.call(env, "status").stdout)["settings"]
            self.assertNotIn("intruderStorePassword", st)
            self.assertNotIn("intruderPasswordDisplay", st)

    def test_photo_is_off_by_default_and_settings_lists_work(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = self.env(tmp)
            r = json.loads(self.call(env, "capture-evidence", "123").stdout)
            self.assertEqual(r["reason"], "disabled")
            self.assertEqual(self.call(env, "set", "postureCategories", '["def","net","bogus"]').returncode, 0)
            s = json.loads(slurp(env["PROXIMITY_LOCK_SETTINGS_FILE"]))
            self.assertEqual(s["postureCategories"], ["def", "net", "bogus"])
            st = json.loads(self.call(env, "status").stdout)
            self.assertEqual(st["settings"]["postureCategories"], ["def", "net"], "unknown categories are dropped on load")
            self.assertEqual(self.call(env, "set", "postureCategories", "not-json").returncode, 1)
            self.assertEqual(st["settings"]["uiDesign"], "halo")
            self.assertTrue(st["settings"]["samaraCorner"])
            self.call(env, "set", "uiDesign", "classic")
            self.assertEqual(json.loads(self.call(env, "status").stdout)["settings"]["uiDesign"], "classic")
            self.call(env, "set", "uiDesign", "nonsense")
            self.assertEqual(json.loads(self.call(env, "status").stdout)["settings"]["uiDesign"], "halo")
            self.assertFalse(st["settings"]["intruderPhoto"])

    def test_posture_ack_command_journals_the_decision(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = self.env(tmp)
            self.assertEqual(self.call(env, "posture").returncode, 0)
            r = self.call(env, "posture-ack", "usb:dead:beef", "Test stick")
            self.assertEqual(r.returncode, 0, r.stderr)
            self.assertTrue(json.loads(r.stdout)["ok"])
            events = json.loads(self.call(env, "journal", "5").stdout)["events"]
            self.assertEqual(events[0]["type"], "alert_seen")
            self.assertEqual(events[0]["data"]["label"], "Test stick")
            self.assertTrue(json.loads(self.call(env, "journal-verify").stdout)["ok"])
            self.assertFalse(json.loads(self.call(env, "posture-ack", "nonsense").stdout)["ok"])
            kinds = [e["type"] for e in json.loads(self.call(env, "journal", "10").stdout)["events"]]
            self.assertEqual(kinds.count("alert_seen"), 1, "a failed acknowledgement is not journaled")

    def test_posture_command_returns_all_categories(self):
        with tempfile.TemporaryDirectory() as tmp:
            env = self.env(tmp)
            r = self.call(env, "posture")
            self.assertEqual(r.returncode, 0, r.stderr)
            data = json.loads(r.stdout)
            self.assertEqual([c["id"] for c in data["categories"]], pp.CATEGORY_IDS)
            self.assertIn("vitals", data)
            self.assertEqual(stat.S_IMODE(os.stat(env["PROXIMITY_LOCK_BASELINE_FILE"]).st_mode), 0o600)


if __name__ == "__main__":
    unittest.main()
