"""Proximity Lock — append-only event journal with a hash chain.

Every line is one JSON event. Each event stores the SHA-256 of the previous event, so removing
or editing an earlier line breaks the chain and `verify()` reports where.

Honest limits (also written in the manual): the chain detects accidental damage and partial
tampering. Someone who controls your whole user account can rewrite the entire file consistently.
For stronger guarantees, copy the printed head hash somewhere the attacker cannot reach.

The journal never stores passwords. Wrong-password attempts keep their own file
(proximity-lock-intruders.json) which the owner chose to display; the journal only references them.
"""

import fcntl
import hashlib
import json
import os
import time
from typing import Any, Dict, List, Optional, Tuple

import proximity_common as common

GENESIS = "0" * 64
MAX_LINES = 5000
VERSION = 1


def journal_path() -> str:
    return common.env_path("PROXIMITY_LOCK_JOURNAL_FILE", "proximity-lock-journal.jsonl")


def _canonical(entry: Dict[str, Any]) -> str:
    return json.dumps(entry, sort_keys=True, separators=(",", ":"), ensure_ascii=False)


def _entry_hash(entry_without_hash: Dict[str, Any]) -> str:
    return hashlib.sha256(_canonical(entry_without_hash).encode("utf-8")).hexdigest()


def _read_lines(path: str) -> List[str]:
    try:
        with open(path, "r", encoding="utf-8") as f:
            return [ln for ln in f.read().splitlines() if ln.strip()]
    except OSError:
        return []


def _last_state(lines: List[str]) -> Tuple[int, str]:
    """(last seq, last hash) of an existing journal, or (0, GENESIS)."""
    for raw in reversed(lines):
        try:
            e = json.loads(raw)
            return int(e.get("seq", 0)), str(e.get("hash") or GENESIS)
        except (ValueError, TypeError):
            continue
    return 0, GENESIS


def _clean_data(data: Optional[Dict[str, Any]]) -> Dict[str, Any]:
    out: Dict[str, Any] = {}
    for k, v in (data or {}).items():
        key = common.sanitize_text(k, 32)
        if isinstance(v, (int, float, bool)) or v is None:
            out[key] = v
        elif isinstance(v, (list, tuple)):
            out[key] = [common.sanitize_text(x, 80) for x in v][:20]
        else:
            out[key] = common.sanitize_text(v, 160)
    return out


def append_event(event_type: str, data: Optional[Dict[str, Any]] = None, now: Optional[float] = None) -> Dict[str, Any]:
    path = journal_path()
    parent = os.path.dirname(path)
    os.makedirs(parent, exist_ok=True)
    ts = time.time() if now is None else now
    fd = os.open(path, os.O_RDWR | os.O_CREAT | os.O_APPEND, 0o600)
    try:
        os.fchmod(fd, 0o600)
        fcntl.flock(fd, fcntl.LOCK_EX)
        with os.fdopen(os.dup(fd), "r", encoding="utf-8") as rf:
            lines = [ln for ln in rf.read().splitlines() if ln.strip()]
        if len(lines) >= MAX_LINES:
            seq, head = _last_state(lines)
            os.replace(path, path + ".1")
            os.close(fd)
            fd = os.open(path, os.O_RDWR | os.O_CREAT | os.O_APPEND, 0o600)
            os.fchmod(fd, 0o600)
            fcntl.flock(fd, fcntl.LOCK_EX)
            marker = {"v": VERSION, "seq": seq + 1, "ts": time.strftime("%Y-%m-%dT%H:%M:%S", time.localtime(ts)),
                      "type": "rotated", "data": {"previous": os.path.basename(path) + ".1"}, "prev": head}
            marker["hash"] = _entry_hash(marker)
            os.write(fd, (_canonical(marker) + "\n").encode("utf-8"))
            lines = [_canonical(marker)]
        seq, head = _last_state(lines)
        entry: Dict[str, Any] = {
            "v": VERSION,
            "seq": seq + 1,
            "ts": time.strftime("%Y-%m-%dT%H:%M:%S", time.localtime(ts)),
            "type": common.sanitize_text(event_type, 40),
            "data": _clean_data(data),
            "prev": head,
        }
        entry["hash"] = _entry_hash(entry)
        os.write(fd, (_canonical(entry) + "\n").encode("utf-8"))
        os.fsync(fd)
        return entry
    finally:
        try:
            fcntl.flock(fd, fcntl.LOCK_UN)
        except OSError:
            pass
        os.close(fd)


def read_events(limit: int = 100) -> List[Dict[str, Any]]:
    out: List[Dict[str, Any]] = []
    for raw in _read_lines(journal_path())[-max(1, limit):]:
        try:
            e = json.loads(raw)
        except ValueError:
            continue
        if isinstance(e, dict):
            out.append({
                "seq": int(e.get("seq", 0)),
                "ts": common.sanitize_text(e.get("ts"), 24),
                "type": common.sanitize_text(e.get("type"), 40),
                "data": _clean_data(e.get("data") if isinstance(e.get("data"), dict) else {}),
            })
    return list(reversed(out))


def verify() -> Dict[str, Any]:
    """Walk the chain. Returns {ok, events, head, brokenAt, reason}."""
    lines = _read_lines(journal_path())
    prev = None
    count = 0
    for i, raw in enumerate(lines, start=1):
        try:
            e = json.loads(raw)
        except ValueError:
            return {"ok": False, "events": count, "head": prev or GENESIS, "brokenAt": i, "reason": "unreadable line"}
        claimed = e.get("hash")
        body = {k: v for k, v in e.items() if k != "hash"}
        if _entry_hash(body) != claimed:
            return {"ok": False, "events": count, "head": prev or GENESIS, "brokenAt": int(e.get("seq", i)), "reason": "entry was modified"}
        if prev is None:
            # First line: must start from genesis, or be the marker written when the file was rotated.
            if e.get("prev") != GENESIS and e.get("type") != "rotated":
                return {"ok": False, "events": 0, "head": GENESIS, "brokenAt": int(e.get("seq", i)), "reason": "the start of the journal was removed"}
        elif e.get("prev") != prev:
            return {"ok": False, "events": count, "head": prev, "brokenAt": int(e.get("seq", i)), "reason": "an earlier entry was removed or reordered"}
        prev = claimed
        count += 1
    return {"ok": True, "events": count, "head": prev or GENESIS, "brokenAt": None, "reason": ""}
