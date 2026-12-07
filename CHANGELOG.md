# Changelog

## 1.6.2 — 2026-12-07

Answers the maintainer review of 1.6.1 (marketplace #17321, Medium).

- **One shared lock for the intruder log.** The photo helper now runs alongside log and clear operations, and each of them read, modified and rewrote the whole file, so one could overwrite a newer failed-unlock entry or bring back entries that had just been cleared. `log-intruder`, `clear-intruders`, the photo attachment and the legacy scrub now all hold the same exclusive `flock` (`proximity-lock-intruders.json.lock`, mode 0600) across the whole read, modify and write. The camera still runs outside the lock (it is slow); the event is looked up again under the lock and only an entry that still exists, and has no photo yet, receives the image. Otherwise the photo file is deleted (`not-attached`). If the lock cannot be taken, `log-intruder` and `clear-intruders` fail instead of writing unlocked. Covered by tests: clear while the camera runs, a newer entry logged while the camera runs, and ten parallel failed unlocks.

## 1.6.1 — 2026-12-07

Answers the maintainer review of 1.6.0 (marketplace #16552, Medium).

- **The intruder photo is bound to a persisted entry.** `log-intruder` now writes the entry first and returns its stable `intruderId`; if the write fails it returns `{"ok": false, "intruderId": 0}` and exit code 1, and no photo is taken. `capture-evidence` takes that id (not an attempt number), validates it against the stored entries before touching the camera, attaches the photo to exactly that entry, refuses an unknown id or an entry that already has a photo, and discards the file if it cannot be attached. Ids are strictly increasing, so two failures with the same attempt number can never be confused. Covered by `tests/test_proximity_lock.py`.
- `Panel.qml`: use `Commons.Color.*` instead of bare `Color.*`, which Qt 6.12 (Omarchy 4.5+) shadows with its own `Color` type (marketplace check `qt612-unqualified-color`).

## 1.6.0 — 2026-12-02

Closes the three non-blocking notes of the marketplace review of 1.5.0 and two gaps found in an audit.

- **Public context now really blocks hands-free unlock.** `context: public` was documented as "no automatic unlock" but the unlock decision never read it. `ProximityModel.isHandsFreeUnlockAllowed` is now part of the decision; with Public, the phone being near no longer unlocks (FIDO2 key or password still do). Covered by `tests/test_unlock_gate.py`.
- **Intruder photo is wired.** With `intruderPhoto` on, a failed unlock takes one frame after the journal entry exists and attaches it to that entry (`capture-evidence <entry id>`, since 1.6.1). Off by default; the typed password is still never read.
- **Docs:** README and manuals now list every outgoing request (Open-Meteo, Feodo/abuse.ch, SANS ISC, GitHub advisories) and explain that enrollment and reconnect can change Bluetooth trust and adapter state.
- `BarWidget.qml`: renamed the local `settings` property to `lockSettings` so it no longer shadows the base type's property.
- Tests no longer write to the real journal, baseline or evidence folder.

## 1.5.1 — 2026-11-20

- **Deterrent without a password:** the lock screen shows an escalating warning (1-2 attempts: recorded and visible to the owner; 3-4: repeated and flagged; 5+: intrusion flagged), in six languages. Every claim is true: the journal is hash-chained and the owner sees the "while you were away" report.

## 1.5.0 — 2026-11-20

Security release, in response to the marketplace review of 1.4.0 (high severity).

- **The typed password is never read, shown or stored.** It stays inside the PAM exchange and is cleared as soon as PAM answers. A failed unlock is recorded as time, attempt number and phone state only, on screen, in the panel and in the journal.
- **A PAM error is no longer counted as a wrong password** (it can happen with the correct password). It shows a neutral message and records nothing as an intrusion.
- Removed the settings `intruderPasswordDisplay` and `intruderStorePassword`, the `log-intruder` password channel (argv and environment) and `maskPassword`/`displayedAttempt`. Old entries in `proximity-lock-intruders.json` are scrubbed of passwords on first read.
- Rewrote the affected texts in all six languages; manuals, README and tests updated (a regression test proves no password can reach the helper, the intruders file or the journal).

## 1.4.0 — 2026-11-20

- **Presence Halo lock screen** (`PresenceHalo.qml`, `PostureBars.qml`, `PosturePopup.qml`, `PostureModel.js`): one instrument for the phone's distance, surrounded by 7 sectors for the state of the computer. Click a sector for every check in it. Calm by default: one sentence only when something needs attention. `uiDesign: classic` restores the previous screen.
- **System posture engine** (`bin/proximity_posture.py`): Defense, Configuration, Devices, Exposure, Traffic, AI agents, Privacy. Detects what exists, never assumes; missing tools are "unavailable", never alerts. No root, read-only. Learned baseline, per-alert **Seen** button and "Seen all", all journaled.
- **Tamper-evident journal** (`bin/proximity_journal.py`, hash chain, never stores passwords) and optional **intruder photo** (`bin/proximity_evidence.py`, off by default).
- **Wrong password** is shown masked on screen (`pa******`); the full text is stored only if `intruderStorePassword` is on.
- **New panel** (`PanelContent.qml` and reusable `P*.qml` pieces): five pages, grouped settings, journal and integrity check.
- **New bar icon** (`BrandMark.qml`): a shield with a keyhole or check mark, state animations, readable at 14 px.
- **SAMARA** (`SamaraScene.qml`): a procedurally drawn seed-to-tree cycle on the About page and in the lock screen corner.
- **Security fixes**: the wrong password no longer travels on the command line; unknown RSSI no longer allows unlock; threat feeds never show invented data; the password field border follows the Halo state.
- New settings: `uiDesign`, `discreetMode`, `context`, `samaraCorner`, `reduceMotion`, `hardwareLine`, `reportMinAwaySec`, `postureEnabled`, `postureIntervalSec`, `postureCategories`, `aiProcessNames`, `watchExtraFiles`, `netIgnoreProcesses`, `intruderPasswordDisplay`, `intruderStorePassword`, `intruderPhoto`, `cameraDevice`.
- Manuals: `docs/MANUAL.md` (RO) and `docs/MANUAL.en.md`. 72 automated tests.
- fr/hu/de/es texts for the new interface are machine-made and need review by native speakers.

## 1.3.0 — 2026-11-14

- **6-Language Internationalization & Live In-Panel Language Selector (`PluginTranslations.qml`, `i18n/*.json`, `Panel.qml`, `LockView.qml`, `Service.qml`, `BarWidget.qml`, `bin/proximity-lock-bt`)**:
  - Added full translation catalogs for 6 languages: **Română (`ro`), English (`en`), Français (`fr`), Magyar (`hu`), Deutsch (`de`), Español (`es`)** plus **`Auto` (`auto`)** mode.
  - Created custom `PluginTranslations.qml` component supporting `overrideLanguage` (`"ro"`, `"en"`, `"fr"`, `"hu"`, `"de"`, `"es"`, or `"auto"`) and reactive `formatLocale` (`ro_RO`, `en_US`, `fr_FR`, `hu_HU`, `de_DE`, `es_ES`) for real-time UI and Lock Screen date formatting without restarting `omarchy-shell`.
  - Added a capsule-pill **Language Selector bar** at the top of `Panel.qml` (`setting.language`) persisting `settings.language` via `proximity-lock-bt set language <code>`.
- **Fluid Borderless "Floating HUD", 3-Line Stacked Hero Password Pill & Static Side Telemetry (`LockView.qml`, `Panel.qml`)**:
  - Removed rectangular boxes and outer borders (`color: "transparent"`, `border.width: 0`) from all Lock Screen information panels (`weatherCard`, `intruderCard`, `sansStormCard`, `threatIntelCard`, `c2ShieldCard`), replacing them with fine horizontal fading gradient lines (`Gradient.Horizontal`).
  - Redesigned the **Intruder Deterrence HUD (`intruderDeterrenceCard`)** to put the **attempted password in the spotlight at the top** inside a dark-tinted (`0.90` alpha) **3-line vertically stacked Hero Pill (`heroPasswordPill`, `radius: 28`)** so text never overlaps horizontally in any language:
    1. Line 1: `󰀦  <lock.intruderAttemptLabel>  •  <timestamp>`
    2. Line 2: `"<attempted_password>"` alone on its own full-width line in large bold white (`Style.font.heading + 6`)
    3. Line 3: Concise persistence warning (`lock.intruderCompactNote`).
  - Removed the oscilloscope (`cveWaveCanvas`), spectrum bars (`c2SpectrumCanvas`), sliding top scan bars, and pulsing/cycling animations from the left and right Lock Screen telemetry panels (`sansStormCard`, `threatIntelCard`, `c2ShieldCard`), keeping them completely static and distraction-free.
  - Refined `Panel.qml` interior so buttons, badges, setting rows, selector chips, and intruder log entries use full capsule pills (`radius: height / 2`) with proper `elide` constraints so long strings never overlap.
- **1-Hour Lock Screen Timeout Fix on Manual "Lock Now" (`Service.qml`)**:
  - Updated `armBlankTimer()` and `idleBlankTimer` (`idleMs: 3600000`) so the configured **1-hour (`3600s`)** screen timeout applies whenever the session is locked (including manual **Lock Now** when Bluetooth auto-lock `enabled` is `false`), and guarded `ShellIpc.lock()` against false `noteSleepRequested()` triggers.
- **Bluetooth Auto-Unblock & Wayland Session Lock Surface Fix (`bin/proximity-lock-bt`, `Service.qml`, `LockView.qml`)**:
  - Enhanced `cmd_reconnect` in `bin/proximity-lock-bt` to automatically run `rfkill unblock bluetooth` and `bluetoothctl power on` before connecting.
  - Moved `LayoutMirroring` inside `LockView.qml` to prevent `WlSessionLockSurface::contentItem` non-bindable warnings, and decoupled `cyberHudEnabled` from `btEnabled` in `Service.qml`.

## 1.2.0 — 2026-11-13

- **Transparent Lock Screen Weather Card (`LockView.qml`)**: Made the weather card background 100% transparent (`color: "transparent"`) with a subtle cyan outline so the wallpaper and animated Cyber Security HUD remain visible underneath.
- **Bucharest Default Weather Location (`bin/proximity-lock-bt`, `Service.qml`, `Panel.qml`)**: Set default `weatherCity` to `"București"` (`44.4268, 26.1025`) with built-in fast coordinates (`KNOWN_CITY_COORDS`) for instant resolution without extra geocoding round-trips.
- **Animated Intruder Deterrence Window (`LockView.qml`)**:
  - Smooth entrance/exit transitions (`opacity`, `scale` from `0.96`, `height`) using `Style.duration(ms)` and `Style.easeOut` / `Easing.OutCubic`.
  - Dynamic alert recoil/shake animation (`intruderHitAnim`), scale pulse, and red border/surface flash triggered on every failed password attempt, plus a continuous top laser scan-line and animated row entrances.
  - Added dedicated **Non-Volatile Persistence Specifications (`lock.intruderSpecTitle` / `lock.intruderSpecBody`)** and `MEMORAT PE DISC • FSYNC` badge explaining that attempted passwords are written synchronously (`NVMe/SSD fsync • 0600`) and remain permanently stored even if the PC is powered off, unplugged, or forcibly rebooted.
  - Added custom psychological deterrence message (`lock.intruderCustomQuote`).
- **Live Cyber Threat Intelligence HUD Feed (`bin/proximity-lock-bt`, `Service.qml`, `LockView.qml`)**:
  - Pulls live cybersecurity telemetry over HTTPS (cached in `~/.config/omarchy/proximity-lock-threat-cache.json`, mode `0600`):
    1. **SANS Internet Storm Center (`isc.sans.edu`)** global `INFOCON` status.
    2. **abuse.ch Feodo Tracker Botnet C2 Blocklist** cross-checked against local active TCP connections (`ss -tnH state established`).
    3. **Global CVE Vulnerability Advisories (`api.github.com/advisories`)** displaying the latest 3 reviewed CVEs with severity badges (`CRITICAL`, `HIGH`, `MEDIUM`, `LOW`) and automatic 4-second highlight cycling.

## 1.1.0 — 2026-11-13

- Added master **Enable / Disable** toggle (`enabled` setting and `proximity-lock-bt toggle` CLI verb).
- Added header **Enable / Disable** button and disabled status banner in `Panel.qml`.
- Added right-click / middle-click quick toggle directly on the status bar icon (`BarWidget.qml`).
- Updated status bar padlock icon (`BrandMark.qml` / `BarWidget.qml`) to turn **green (`#22C55E`)** when enabled and **red (`#EF4444`)** when disabled.
- Added **1-hour Lock Screen display timeout** (`lockScreenTimeoutSec: 3600`, configurable in `Panel.qml`: `1m`, `15m`, `30m`, `1h`, `Never`).
- Added animated **Cyber Security HUD (`CyberSecurityHud.qml`)** on the Lock Screen with orbital cryptographic radar, laser sweep, constellation security nodes, and live HCI telemetry.
- Added stylized **Clock & Weather header** on the Lock Screen with automatic IP/Omarchy geolocation + Open-Meteo integration and city selector.
- Added **Intruder Deterrence & Audit Log**: displays failed password attempts in plaintext with date and time directly on the Lock Screen to deter intruders, and persists them in `~/.config/omarchy/proximity-lock-intruders.json` (`0600`) with a dedicated viewer and **Clear log** button in `Panel.qml`.

## 1.0.0 — 2026-11-12

- Initial release of **Proximity Lock** (`samara-hub-ro.proximity-lock`) for Omarchy.
- Custom Canvas-drawn crimson padlock icon (`BrandMark.qml`, `#EF4444`) with animated open/closed shackle and live countdown badge in the Omarchy status bar.
- Multi-layered Bluetooth authentication and anti-spoofing engine (`bin/proximity-lock-bt`):
  - BlueZ D-Bus `org.bluez.Device1` verification (`Paired`, `Bonded`, `Trusted`, `Connected`).
  - Linux Kernel HCI socket (`AF_BLUETOOTH` / `BTPROTO_HCI`) verification of `HCIGETCONNINFO` (`HCI_LM_AUTH = 0x0002` + `HCI_LM_ENCRYPT = 0x0004`) and `HCIGETAUTHINFO`.
  - Deterministic `SHA-256` device profile fingerprint persisted with `0600` permissions in `~/.config/omarchy/proximity-lock-device.json`.
  - Real-time hardware RSSI measurement via HCI `Read_RSSI` (`0x1405`) with EMA smoothing (`ProximityModel.js`).
- Complete `WlSessionLock` lock screen (`Service.qml`, `LockView.qml`) supporting password, fingerprint (`omarchy-lock-fingerprint`), and automatic Bluetooth proximity unlock.
- **Smart Pause** protection to prevent re-lock loops when unlocking manually with a password while the phone is away.
- Bilingual support (`i18n/ro.json` and `i18n/en.json`).
