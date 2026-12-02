# Proximity Lock

A lock screen for [Omarchy](https://omarchy.org) that locks and unlocks by your phone's proximity and shows the live security state of your computer in one calm instrument.

![Lock screen](docs/screenshots/lock-calm.png)

- **Phone proximity** by cryptographically verified Bluetooth (BlueZ pairing + kernel HCI authentication and encryption), with your password, fingerprint or a FIDO2 key always available.
- **Presence Halo**: the phone's distance as a ring, surrounded by 7 live sectors: Defense, Configuration, Devices, Exposure, Traffic, AI agents, Privacy. Quiet when all is well; one sentence when it is not. Click a sector for every check.
- **Tamper-evident journal** (hash chain, never stores passwords), optional intruder photo (off by default), failed unlocks recorded as time, attempt number and phone state only (the typed password is never read or stored).
- **Discreet mode**: a stranger sees only the ring, never the state of your computer.
- A new bar icon, a five-page panel and a small [SAMARA](docs/MANUAL.en.md) seed that grows into a tree.

| Failed unlock | Sector details | Panel |
|---|---|---|
| ![](docs/screenshots/lock-wrong-password.png) | ![](docs/screenshots/lock-sector-details.png) | ![](docs/screenshots/panel-presence.png) |

## Install

Requires Omarchy with the Quickshell shell (plugin API with the `authentication` capability, Omarchy 4.0.3 or newer).

```bash
omarchy plugin add https://github.com/samara-hub-ro/samara-proximity-lock
# or, from a clone:
git clone https://github.com/samara-hub-ro/samara-proximity-lock ~/omarchy-proximity-lock
~/omarchy-proximity-lock/bin/install.sh        # asks before changing anything in shell.json
```

Omarchy can use only one lock screen, so enabling this plugin means disabling `omarchy.lock`. The installer asks first and backs up `shell.json`. Then press `Ctrl+Super+L` to lock.

**If you ever get locked out**, press `Ctrl+Alt+F3`, log in and run `proximity-lock-rescue to-omarchy-lock` (shipped in `bin/`, see the manual), or `proximity-lock-bt set uiDesign classic` for the previous screen.

## Remove

```bash
omarchy plugin remove samara-hub-ro.proximity-lock
```

Then re-enable the official lock if you want it back (`omarchy.lock` in `~/.config/omarchy/shell.json`, `disabledPlugins`). Your settings and journal live in `~/.config/omarchy/proximity-lock-*.json*` and `~/.config/omarchy/proximity-lock-evidence/`; delete them to remove all data.

## Dependencies

Required: `python3` (3.9+), BlueZ with `busctl` (systemd), Omarchy/Quickshell.

Optional (each missing tool just makes its row "unavailable", never an alert): `ss` (iproute2), `nmcli`, `bluetoothctl`, `tailscale`, `pactl`, `pw-dump`, `nvidia-smi`, `checkupdates` or `apt`, `arch-audit`, `snapper`, `ffmpeg` or `fswebcam` (only for the intruder photo, off by default).

## What it reads, writes and sends

- **Reads** (no root, read-only): process and socket lists, sysfs hardware sensors, USB devices, Wi-Fi name, the hashes of a small set of sensitive files (PAM files of this lock, `~/.ssh`, shell start-up files, autostart, `crontab`, this plugin's own code) to notice changes. File contents are never stored or shown.
- **Writes** only its own files in `~/.config/omarchy/proximity-lock-*` (permissions `0600`) and, if you turn it on, photos in `~/.config/omarchy/proximity-lock-evidence/` (`0700`). It never changes system settings. The installer edits `shell.json` only with your consent and after a backup.
- **Sends** only plain read requests to public sources, with nothing about your computer in them: weather (Open-Meteo) for your configured city, and threat-intelligence feeds used for local comparison and the status line: the Feodo botnet blocklist (abuse.ch), the SANS Internet Storm Center (`isc.sans.edu`, threat level and top ports) and GitHub security advisories (`api.github.com`). The state of your computer, the journal and photos never leave the machine.
- **Bluetooth trust:** enrolling a phone and the *reconnect* action act on BlueZ: they can mark the device trusted, pair or reconnect it, and may power the adapter on. Removing the phone in the panel reverts the enrollment; trust set in your system Bluetooth settings is yours to revoke there.
- **Camera:** off by default. When on, one frame per wrong password, stored locally, and the camera light turns on.

## Documentation

- [Manual (English)](docs/MANUAL.en.md), [Manual (Română)](docs/MANUAL.md)
- [Changelog](CHANGELOG.md)
- Development notes: [CLAUDE.md](CLAUDE.md). Tests: `python3 tests/test_proximity_lock.py`, `tests/test_posture.py`, `tests/test_i18n_usage.py`, and `tests/test_posture_model.py` (needs Node).

## License

MIT. See [LICENSE](LICENSE). The French, Hungarian, German and Spanish texts of the newer interface are machine-made and welcome corrections.
