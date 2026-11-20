#!/usr/bin/env bash
set -euo pipefail

PLUGIN_ID="samara-hub-ro.proximity-lock"
OLD_PLUGIN_ID="samara-hub-ro.omalock"
SRC_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEST_DIR="${HOME}/.config/omarchy/plugins/${PLUGIN_ID}"
OLD_DEST_DIR="${HOME}/.config/omarchy/plugins/${OLD_PLUGIN_ID}"
SHELL_JSON="${HOME}/.config/omarchy/shell.json"

chmod +x "${SRC_DIR}/bin/proximity-lock-bt" "${SRC_DIR}/poster.sh"

mkdir -p "${HOME}/.config/omarchy/plugins"

# Only ever replace a symlink created by this script. A real directory is never deleted.
if [[ -L "${OLD_DEST_DIR}" ]]; then
  rm -f "${OLD_DEST_DIR}"
fi
if [[ -L "${DEST_DIR}" ]]; then
  rm -f "${DEST_DIR}"
elif [[ -e "${DEST_DIR}" ]]; then
  echo "[Proximity Lock] ${DEST_DIR} already exists and is not a link created by this script." >&2
  echo "[Proximity Lock] Remove it yourself (or use 'omarchy plugin remove') and run this again." >&2
  exit 1
fi
ln -s "${SRC_DIR}" "${DEST_DIR}"
echo "[Proximity Lock] Linked ${DEST_DIR} -> ${SRC_DIR}"

# Omarchy can use only one lock screen. Disabling the others edits shell.json, so ask first.
APPLY_SHELL_CONFIG=0
if [[ -f "${SHELL_JSON}" ]]; then
  if [[ "${1:-}" == "--yes" ]]; then
    APPLY_SHELL_CONFIG=1
  elif [[ -t 0 ]]; then
    echo "[Proximity Lock] This will disable the other lock screen plugins (including omarchy.lock) in ${SHELL_JSON}."
    echo "[Proximity Lock] A backup is made first. To undo: proximity-lock-rescue to-omarchy-lock (see docs)."
    read -r -p "[Proximity Lock] Continue? [y/N] " answer
    [[ "${answer}" =~ ^[Yy]$ ]] && APPLY_SHELL_CONFIG=1
  else
    echo "[Proximity Lock] Not interactive: leaving ${SHELL_JSON} unchanged. Run with --yes to apply it."
  fi
  (( APPLY_SHELL_CONFIG )) || echo "[Proximity Lock] ${SHELL_JSON} left unchanged. Enable the plugin and disable other lock plugins yourself."
fi

if [[ -f "${SHELL_JSON}" && "${APPLY_SHELL_CONFIG}" == "1" ]]; then
  BACKUP="${SHELL_JSON}.bak.proximity-lock.$(date +%s)"
  cp "${SHELL_JSON}" "${BACKUP}"
  echo "[Proximity Lock] Backed up shell.json to ${BACKUP}"

  python3 - "${SHELL_JSON}" "${PLUGIN_ID}" "${OLD_PLUGIN_ID}" <<'PY'
import json
import sys

shell_path = sys.argv[1]
plugin_id = sys.argv[2]
old_plugin_id = sys.argv[3]

with open(shell_path, "r", encoding="utf-8") as f:
    cfg = json.load(f)

# 1. Clean up old plugin ID and ensure bar.layout.right contains samara-hub-ro.proximity-lock
bar = cfg.setdefault("bar", {})
layout = bar.setdefault("layout", {})
right = layout.setdefault("right", [])
right[:] = [x for x in right if not (isinstance(x, dict) and x.get("id") == old_plugin_id)]

already_in_bar = any(isinstance(x, dict) and x.get("id") == plugin_id for x in right)
if not already_in_bar:
    bt_idx = next(
        (i for i, x in enumerate(right) if isinstance(x, dict) and x.get("id") == "omarchy.bluetooth"),
        None,
    )
    entry = {"id": plugin_id}
    if bt_idx is not None:
        right.insert(bt_idx, entry)
    else:
        right.append(entry)

# 2. Ensure plugins[] contains samara-hub-ro.proximity-lock (and remove old ID)
plugins = cfg.setdefault("plugins", [])
plugins[:] = [x for x in plugins if not (isinstance(x, dict) and x.get("id") == old_plugin_id)]
if not any(isinstance(x, dict) and x.get("id") == plugin_id for x in plugins):
    plugins.insert(0, {"id": plugin_id})

# 3. Ensure samara-hub-ro.proximity-lock is not in disabledPlugins, and disable conflicting lock services
disabled = cfg.setdefault("disabledPlugins", [])
for rem in (plugin_id, old_plugin_id):
    while rem in disabled:
        disabled.remove(rem)

for other_lock in ("omarchy.lock", "erijl.lock", "hello-lock", "io.github.sirjul1337.lock-explorer", "shmall.lock"):
    if other_lock not in disabled:
        disabled.append(other_lock)

with open(shell_path, "w", encoding="utf-8") as f:
    json.dump(cfg, f, indent=2, ensure_ascii=False)
    f.write("\n")
PY
  echo "[Proximity Lock] Updated ${SHELL_JSON}"
fi

if command -v omarchy-shell >/dev/null 2>&1; then
  omarchy-shell shell rescanPlugins >/dev/null 2>&1 || true
  echo "[Proximity Lock] Triggered omarchy-shell rescanPlugins"
fi

echo "[Proximity Lock] Installation complete!"
