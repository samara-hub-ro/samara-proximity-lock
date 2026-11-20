"""Proximity Lock — shared helpers for the posture, journal and evidence modules.

Kept dependency-free (stdlib only) so the plugin runs on any distribution.
"""

import json
import os
import re
import tempfile
from typing import Any, Dict, Optional


def config_dir() -> str:
    xdg = os.environ.get("XDG_CONFIG_HOME")
    base = xdg if xdg else os.path.join(os.path.expanduser("~"), ".config")
    return os.path.join(base, "omarchy")


def runtime_dir() -> str:
    return os.environ.get("XDG_RUNTIME_DIR") or "/tmp"


def env_path(env_var: str, default_name: str) -> str:
    """Path of a state file: an environment override (used by tests) or the config dir."""
    override = os.environ.get(env_var)
    return override if override else os.path.join(config_dir(), default_name)


def sanitize_text(value: Any, max_len: int = 64) -> str:
    raw = str("" if value is None else value)
    cleaned = re.sub(r"[\x00-\x1f\x7f-\x9f  ]", " ", raw).strip()
    return cleaned[:max_len]


def atomic_write_json(path: str, data: Any, mode: int = 0o600) -> None:
    parent = os.path.dirname(path)
    os.makedirs(parent, exist_ok=True)
    fd, tmp_path = tempfile.mkstemp(prefix=".proximity.", dir=parent, text=True)
    try:
        os.fchmod(fd, mode)
        with os.fdopen(fd, "w", encoding="utf-8") as f:
            json.dump(data, f, indent=2, sort_keys=True, ensure_ascii=False)
            f.write("\n")
            f.flush()
            os.fsync(f.fileno())
        os.replace(tmp_path, path)
        os.chmod(path, mode)
    except Exception:
        try:
            os.unlink(tmp_path)
        except OSError:
            pass
        raise


def load_json_file(path: str) -> Optional[Dict[str, Any]]:
    try:
        with open(path, "r", encoding="utf-8") as f:
            data = json.load(f)
            if isinstance(data, dict):
                return data
    except Exception:
        pass
    return None


def read_text(path: str, limit: int = 65536) -> Optional[str]:
    try:
        with open(path, "r", encoding="utf-8", errors="replace") as f:
            return f.read(limit)
    except OSError:
        return None
