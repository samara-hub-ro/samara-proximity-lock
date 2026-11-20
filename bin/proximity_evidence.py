"""Proximity Lock — optional intruder photo (evidence) capture.

Off by default (setting `intruderPhoto`). When enabled, a wrong password triggers ONE still frame
from the webcam, saved locally with owner-only permissions. Nothing is ever uploaded.

Portable by design: it tries the capture tools it finds (ffmpeg, then fswebcam) and reports a
reason when none works (no camera, no tool, camera busy or broken) so the journal stays honest.
The camera LED lights up while a frame is taken. This is intentional and is documented in the manual.
"""

import glob
import os
import shutil
import subprocess
import time
from typing import Any, Callable, Dict, List, Optional

import proximity_common as common

MAX_PHOTOS = 30


def evidence_dir() -> str:
    override = os.environ.get("PROXIMITY_LOCK_EVIDENCE_DIR")
    return override if override else os.path.join(common.config_dir(), "proximity-lock-evidence")


def list_cameras() -> List[str]:
    """Video capture nodes. Metadata nodes (odd indexes on many webcams) are skipped when detectable."""
    nodes = sorted(glob.glob("/dev/video[0-9]*"), key=lambda p: int(p.rsplit("video", 1)[1]))
    capture: List[str] = []
    for node in nodes:
        idx = os.path.basename(node)
        caps = common.read_text(f"/sys/class/video4linux/{idx}/index")
        if caps is not None and caps.strip() not in ("", "0"):
            continue
        capture.append(node)
    return capture or nodes


def detect_backend() -> Optional[str]:
    for tool in ("ffmpeg", "fswebcam"):
        if shutil.which(tool):
            return tool
    return None


def _command(backend: str, device: str, out_path: str) -> List[str]:
    if backend == "ffmpeg":
        return ["ffmpeg", "-loglevel", "error", "-y", "-f", "v4l2", "-video_size", "640x480", "-i", device,
                "-vf", "select=gte(n\\,5)", "-frames:v", "1", "-vsync", "vfr", out_path]
    return ["fswebcam", "-q", "-d", device, "-r", "640x480", "--skip", "5", "--no-banner", out_path]


def info() -> Dict[str, Any]:
    """What this machine can do for intruder photos, so the settings page can say so."""
    cams = list_cameras() if glob.glob("/dev/video[0-9]*") else []
    return {"tool": detect_backend() or "", "cameras": len(cams), "device": cams[0] if cams else ""}


def prune(directory: str, keep: int = MAX_PHOTOS) -> None:
    files = sorted(glob.glob(os.path.join(directory, "*.jpg")))
    for old in files[:-keep] if len(files) > keep else []:
        try:
            os.unlink(old)
        except OSError:
            pass


def capture_photo(
    device: str = "auto",
    timeout: float = 5.0,
    runner: Optional[Callable[..., Any]] = None,
    now: Optional[float] = None,
) -> Dict[str, Any]:
    """Take one frame. Returns {ok, file, reason}. `reason` is a stable code for the journal and UI."""
    backend = detect_backend()
    if backend is None:
        return {"ok": False, "file": "", "reason": "no-capture-tool"}
    cams = list_cameras()
    target = device if device and device != "auto" else (cams[0] if cams else "")
    if not target or not os.path.exists(target):
        return {"ok": False, "file": "", "reason": "no-camera"}

    directory = evidence_dir()
    os.makedirs(directory, mode=0o700, exist_ok=True)
    os.chmod(directory, 0o700)
    ts = time.time() if now is None else now
    name = time.strftime("%Y%m%d-%H%M%S", time.localtime(ts)) + ".jpg"
    out_path = os.path.join(directory, name)
    run = runner or subprocess.run
    try:
        proc = run(_command(backend, target, out_path), capture_output=True, text=True, timeout=timeout, check=False)
    except subprocess.TimeoutExpired:
        _discard(out_path)
        return {"ok": False, "file": "", "reason": "timeout"}
    except Exception:
        _discard(out_path)
        return {"ok": False, "file": "", "reason": "capture-error"}
    if getattr(proc, "returncode", 1) != 0 or not os.path.isfile(out_path) or os.path.getsize(out_path) < 512:
        _discard(out_path)
        return {"ok": False, "file": "", "reason": "capture-failed"}
    os.chmod(out_path, 0o600)
    prune(directory)
    return {"ok": True, "file": name, "reason": ""}


def _discard(path: str) -> None:
    try:
        if os.path.exists(path):
            os.unlink(path)
    except OSError:
        pass
