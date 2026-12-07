# Proximity Lock: Manual

> Status: version 1.4 (dev), tested live. The Romanian manual (`MANUAL.md`) is the reference; this is its English edition.
> Translations of the interface into French, Hungarian, German and Spanish were machine-made and should be reviewed by
> native speakers before publishing.

## 1. What it is

Proximity Lock replaces the Omarchy lock screen. It does three things:

1. **Locks and unlocks by phone proximity** (cryptographically verified Bluetooth), with password, fingerprint or a FIDO2 key as alternatives.
2. **Shows the state of your computer** in one clean instrument: the Halo (the phone) surrounded by 7 sectors (Defense, Configuration, Devices, Exposure, Traffic, AI agents, Privacy).
3. **Keeps a journal** of failed attempts and important events, optionally with a photo.

The password is **always** a way in. Nothing in this plugin can disable it.

## 2. Install, update, uninstall

```bash
bin/install.sh        # links the plugin into ~/.config/omarchy/plugins and enables it
```

`install.sh` **disables the other lock plugins** (including `omarchy.lock`) because Omarchy can use only one. It backs up `shell.json` first.

**Rescue** (from any terminal, including `Ctrl+Alt+F3`):

```bash
proximity-lock-rescue status              # which lock is active
proximity-lock-rescue to-omarchy-lock     # go back to the official Omarchy lock
```

> Do not run `omarchy restart shell` or change plugin versions without a spare terminal open. Lock with **Ctrl+Super+L** (Super+L is not the lock key in Omarchy).

## 3. Reading the screen

- **The Halo (middle ring):** the phone's distance. Radius = distance, shape = the last minute of signal, bright dot = "now".
- **The 7 sectors around it:** the state of the computer. Green = fine, amber = to review, red = urgent. When all is well the screen says nothing more; when not, one sentence says what.
- **Click a sector** to open every check in that theme. `Esc` or a click outside closes it.
- **Away report** (column left of the ring): what happened while you were away, after more than a minute locked.
- **Hardware line** (top): CPU, GPUs, NVMe drives, RAM, battery. Shown only after verification.
- **Discreet mode:** a stranger sees only the ring. The state of the computer appears once the enrolled phone is verified (or the key is touched). In a Public context it stays hidden.

### Bar icon and panel

- **Icon:** a shield with a symbol inside: a **keyhole** while the phone is not verified, a **check mark** when it is. Green = on, amber = about to lock, red with a slash = off. Left click opens the panel, right or middle click toggles the plugin. Animations stop with **Lock screen → Reduced motion**.
- **Panel:** five pages. **Presence** (phone, locking rules, FIDO2 key), **Lock screen** (design, language, discreet mode, context, report, hardware, SAMARA seed), **Security** (sectors, "Accept current state", custom lists), **Journal** (wrong passwords, photo, events, integrity check) and **About**.
- **SAMARA:** a small seed falls, takes root and grows into a tree, forever, on the About page and, discreetly (60% opacity), in the lock screen corner. Switch it off under **Lock screen → SAMARA seed in the corner**.

### Alerts: "Seen"

In a sector, rows with a warning (changed file, new USB, open port, new program, new Wi-Fi network) have a **Seen** button. Pressing it makes that item part of your learned "normal", the alert disappears, and the tamper-evident journal records "Alert seen" with the time. **Seen all (N)** does the same for the whole sector. Botnet matches and unverified checks cannot be waved away.

## 4. The 7 sectors: what they check and what they need

Everything is detected, nothing is assumed. A missing tool shows as "unavailable" (neutral), never as an alert. Nothing needs root. Nothing changes the system.

| Sector | Checks | Needs | If missing |
|---|---|---|---|
| **Defense** | firewall, disk encryption, Secure Boot (informational), updates, CVEs in installed packages, latest snapshot | `systemctl` (ufw / firewalld / nftables), `lsblk`, `checkupdates` or `apt`, `arch-audit` and `snapper` (optional) | row is "unavailable" |
| **Configuration** | sensitive files: the lock's PAM files, `~/.ssh`, shell start-up files, autostart, `crontab`, **the plugin's own code** | file reads only | n/a |
| **Devices** | USB (new = warning), connected Bluetooth, Wi-Fi (open = urgent, new network = warning), Tailscale | sysfs, `bluetoothctl`, `nmcli`, `tailscale` (all optional) | row missing |
| **Exposure** | ports open to Wi-Fi/LAN (sensitive ones like 3306 are red) | `ss` | sector unavailable |
| **Traffic** | connections per program, new program on the network, check against the Feodo botnet list | `ss`; the Feodo list comes from the plugin's cache | no list: "not verified", never "clean" |
| **AI agents** | claude, codex, ollama, hermes and others, and which ports they open | `/proc` and `ss`; the name list is configurable (`aiProcessNames`) | "none running" |
| **Privacy** | microphone in use, camera in use, screen shared | `pactl`, `pw-dump`, `/dev/video*` | row unavailable |

A sleeping NVIDIA GPU is **not woken** by the hardware line (that would drain the battery on hybrid laptops).

## 5. Your "normal": the baseline

On first run the plugin **learns** what is normal on your computer: connected USB devices, the Wi-Fi network, programs using the network and fingerprints of watched files. Any later difference becomes a **warning** until you accept it.

- **Exposure is never learned.** A service reachable from the network is not "normal" until you accept it.
- A **legitimate plugin update** (new version in `manifest.json`) is recognised automatically. Plugin code changed **without** a new version shows red.
- Accept one item with **Seen**, everything with `proximity-lock-bt posture-accept`. Reset by deleting `~/.config/omarchy/proximity-lock-baseline.json`.
- **Limit:** if the system was already compromised on first run, the compromised state becomes "normal". Run it first on a trusted system.

## 6. The journal

Two different files with different purposes:

| File | Holds | Passwords |
|---|---|---|
| `proximity-lock-intruders.json` | the last 50 failed attempts, shown on screen and in the panel | **never**: only the time, the attempt number and the phone state |
| `proximity-lock-intruders.json.lock` | empty lock file: every write to the file above (log, clear, photo attach) takes it, so writes cannot overwrite each other | nothing |
| `proximity-lock-journal.jsonl` | events: lock, unlock, wrong password, photo, setting changes, alerts seen, baseline accepted | never |

**Wrong passwords: what is shown and what is saved.** The plugin **never reads, shows or stores** the password you type. It stays inside the authentication flow (PAM) and is cleared as soon as PAM answers. A failed attempt is recorded only as **the time, the attempt number and the phone state**, and the lock screen shows exactly that ("Attempt #3 · 12:34:07"). The deterrent effect remains: whoever tries sees it was recorded.

- **A PAM error is not a wrong password.** If the authentication service reports a technical error (it can happen even with the correct password), the plugin shows "The authentication service reported an error", does not count the attempt and does not record it as an intrusion.
- **Upgrading from 1.4.x:** the settings `intruderPasswordDisplay` and `intruderStorePassword` are gone. Old entries in `proximity-lock-intruders.json` are scrubbed of passwords the first time they are read.

The event journal is **hash-chained**: every entry holds the hash of the one before, so an edited or deleted entry is detected:

```bash
proximity-lock-bt journal-verify     # {"ok": true, "events": N, "head": "..."}
proximity-lock-bt journal 50         # last 50 events
```

**Honest limit:** the chain detects accidental damage and partial tampering. Anyone who controls your whole user account can rewrite the entire file consistently. For stronger guarantees, copy the `head` value somewhere an attacker cannot reach.

## 7. Intruder photo (optional, off by default)

```bash
proximity-lock-bt set intruderPhoto true
```

On every wrong password **one frame** is taken with the webcam and saved in `~/.config/omarchy/proximity-lock-evidence/` (directory `0700`, files `0600`, at most 30). Nothing is uploaded.

- Needs `ffmpeg` or `fswebcam` and a working camera. The panel says what is missing. If something is missing the journal notes the reason (`no-capture-tool`, `no-camera`, `capture-failed`, `timeout`) without errors.
- **The camera light turns on** while a frame is taken. This is intentional.
- **Legal note:** photographing people may be regulated where you live (for example GDPR). Use it only on your own device, in your own space.

## 8. Settings

Change them in the panel or with `proximity-lock-bt set <key> <value>` (lists as JSON, e.g. `'["def","net"]'`).

| Key | Default | Purpose |
|---|---|---|
| `enabled`, `autoLock`, `autoUnlock`, `distanceLock` | see panel | Bluetooth behaviour |
| `uiDesign` | `halo` | `classic` brings back the previous screen (safety net, no code changes) |
| `discreetMode` | `true` | hide the computer's state from anyone not verified |
| `context` | `auto` | `home` / `office` / `public` (public hides details, no automatic unlock) |
| `samaraCorner` | `true` | the SAMARA seed in the lock screen corner |
| `reduceMotion` | `false` | fewer redraws, no shake, no bar animation |
| `hardwareLine` | `true` | the CPU/GPU/NVMe/RAM/battery line |
| `reportMinAwaySec` | `60` | show the away report after this many seconds locked (0 = never) |
| `postureEnabled` | `true` | turn the system checks off completely |
| `postureIntervalSec` | `10` | refresh period (5 to 120), runs only while locked |
| `postureCategories` | all 7 | which sectors are shown |
| `aiProcessNames` | built-in list | your own AI agent / local model names |
| `watchExtraFiles` | `[]` | extra files to watch |
| `netIgnoreProcesses` | `[]` | programs that never raise "new program on the network" |
| `intruderPhoto`, `cameraDevice` | `false`, `auto` | the photo (section 7) |
| `lockScreenTimeoutSec`, `language`, `weatherCity` | see panel | display / language / weather |
| `fidoEnabled`, `fidoLockOnUnplug`, `fidoRequirePhone` | see panel | FIDO2 key |

## 9. What leaves the computer

- **Bluetooth trust:** enrolling a phone and the *reconnect* action act on BlueZ (they can mark the device trusted, pair or reconnect it and power the adapter on). Removing the phone in the panel reverts the enrollment.

- **Weather** (Open-Meteo) for the configured city.
- **Threat-intelligence feeds**, plain read requests used only for local comparison and the status line: the Feodo botnet list (abuse.ch), the SANS Internet Storm Center (`isc.sans.edu`) and GitHub security advisories (`api.github.com`).
- Nothing else. The computer's state, the journal and the photos **never leave** the machine.

## 10. Troubleshooting

| Symptom | Likely cause | What to do |
|---|---|---|
| `Super+L` does nothing | Omarchy locks with `Ctrl+Super+L` | use the right shortcut |
| A sector is grey | the tool is missing (see the table in section 4) | install it or ignore it |
| Configuration is amber after you changed something | a difference from your "normal" | press **Seen** after checking |
| Configuration is red on "Lock screen files" | plugin code changed without a new version | check what changed, then **Seen** if legitimate |
| I am stuck on the lock screen | n/a | `Ctrl+Alt+F3`, log in, `proximity-lock-rescue to-omarchy-lock` |

## 11. Known limits

- Bluetooth RSSI distance is approximate and can be fooled by a relay attack. For secure unlocking also use the FIDO2 key or the password.
- Without root the exact firewall rules and `sudoers` cannot be read; the plugin reports only what it can see.
- `arch-audit` and `snapper` are optional; without them those rows are "unavailable".
