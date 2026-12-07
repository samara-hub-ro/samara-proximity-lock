# CLAUDE.md — Complete Architecture, Handoff & Marketplace Guide for Claude Code

Acest document conține întreaga documentație tehnică, arhitectura de securitate, structura fișierelor de stare și instrucțiunile pas cu pas pentru **Claude Code** (atât pentru dezvoltare ulterioară, cât și pentru publicarea pluginului **Proximity Lock (`samara-hub-ro.proximity-lock`)** pe GitHub și în **Omarchy Plugin Marketplace**).

---

## 1. Identitatea Pluginului

- **Plugin ID**: `samara-hub-ro.proximity-lock`
- **Display Name**: `Proximity Lock`
- **Author**: `samara-hub-ro`
- **Version**: `1.6.1`
- **License**: `MIT`
- **Suggested GitHub Repo Name**: `samara-hub-ro/omarchy-proximity-lock` sau `samara-hub-ro/proximity-lock`
- **Kinds**: `["service", "panel", "bar-widget"]`
- **Capabilities**: `omarchy.capabilities: ["authentication"]`, `omarchy.clonedFrom: "omarchy.lock"`, `keepLoaded: true`
- **Bar Icon (`BrandMark.qml` & `BarWidget.qml`)**:
  - Lacăt vectorial desenat pe `Canvas` (fără dependențe externe SVG/PNG), cu gaură de cheie decupată prin `destination-out`.
  - **Verde (`#22C55E`)** când pluginul este **Activat (`enabled: true`)**.
  - **Roșu (`#EF4444`)** când pluginul este **Dezactivat (`enabled: false`)**.
  - Veriga lacătului este închisă (`shackleOpen: false`) când telefonul înregistrat este conectat și verificat criptografic, și deschisă (`shackleOpen: true`) când pluginul este dezactivat, telefonul este deconectat, în numărătoare inversă sau în modul Smart Pause.
  - **Click stânga** pe iconița din bară deschide/închide panoul; **Click dreapta** (sau **click mijloc**) comută direct starea **Activat / Dezactivat**.

---

## 2. Arhitectura Tehnică și Funcționalitățile Implementate

### A. Securitate Bluetooth Anti-Spoofing (`bin/proximity-lock-bt`)
Un atacator care clonează adresa MAC a telefonului nu poate debloca sesiunea deoarece `bin/proximity-lock-bt` verifică **5 condiții obligatorii** înainte de a seta `cryptoVerified: true`:
1. **Potrivire exactă MAC** (`AA:BB:CC:DD:EE:FF`) cu dispozitivul înregistrat în `~/.config/omarchy/proximity-lock-device.json` (scris atomic cu permisiuni `0600`).
2. **Stare BlueZ D-Bus (`org.bluez.Device1`)**: `Paired == true`, `Bonded == true`, `Connected == true` (interogat prin `/usr/bin/busctl --system --json=short call org.bluez / org.freedesktop.DBus.ObjectManager GetManagedObjects`).
3. **Verificare la nivel de Kernel Linux HCI (`AF_BLUETOOTH` / `BTPROTO_HCI`)**:
   - Folosește un socket HCI neprivilegiat (`socket.socket(socket.AF_BLUETOOTH, socket.SOCK_RAW, socket.BTPROTO_HCI)`) și apelurile `ioctl` `HCIGETCONNINFO` (`0x800448d5`) + `HCIGETAUTHINFO` (`0x800448d7`).
   - Confirmă că `state == BT_CONNECTED (1)` și că biții din `link_mode` conțin simultan **`HCI_LM_AUTH` (`0x0002`)** (autentificare challenge-response cu cheia de 128 biți `Link Key`) și **`HCI_LM_ENCRYPT` (`0x0004`)** (canal radio criptat activ).
4. **Amprentă Criptografică `SHA-256` a profilului dispozitivului**:
   - Calculată determinist peste `Address | AddressType | Modalias | Class | sorted(Standard_UUIDs)`.
5. **Puterea Semnalului Hardware (`HCI Read_RSSI 0x1405`)**:
   - Trimite comanda HCI `OGF_STATUS_PARAM (0x05) | OCF_READ_RSSI (0x0005)` (`0x1405`) pe handle-ul conexiunii active, normalizează atât scala BR/EDR (Golden Receive Power Range în `dB`) cât și BLE (`dBm`) într-un procent `0..100%` și aplică un filtru Exponential Moving Average (EMA, `alpha = 0.45`) în `ProximityModel.js`.

### B. Izolarea `AuthServiceStore` în Omarchy 4.0.3+ (`Bridge.js`)
- În Omarchy 4.0.3+, serviciile cu `clonedFrom: "omarchy.lock"` / `capabilities: ["authentication"]` sunt izolate în `AuthServiceStore` și **nu** sunt expuse în `shell.services` (`bar.shell.serviceFor(...)` returnează `null`).
- `Bridge.js` (`.pragma library`) acționează ca punte singleton în motorul QML între `Service.qml`, `BarWidget.qml` și `Panel.qml`.
- **Notă pentru auditul de securitate din Marketplace**: `Bridge.js` publică **exclusiv** starea de proximitate/audit și metodele de gestiune (`refresh`, `reconnectNow`, `enrollDevice`, `unenrollDevice`, `setSetting`, `toggleEnabled`, `setEnabled`, `clearIntruders`, `refreshWeather`, `resumeSmartPause`, `lockNow`, `openBluetoothPanel`). Nu expune niciodată referința la `Service.qml`, `PamContext` sau parola reală a sesiunii.

### C. Comutator Global Enable / Disable (`enabled`)
- **În `Panel.qml`**:
  - Buton principal **`󰐥 Dezactivează` / `󰐥 Activează`** în antet (dreapta sus, lângă *Blochează acum*).
  - Banner roșu de notificare când pluginul este oprit (*„Proximity Lock este dezactivat”*) cu buton rapid de reactivare și estomparea secțiunilor de configurare (`opacity: 0.55`).
- **În `BarWidget.qml`**:
  - Culoare vie (`isDimmed: false`): **Verde (`#22C55E`)** când `enabled: true` și **Roșu (`#EF4444`)** când `enabled: false`.
  - **Click dreapta / mijloc** pe iconița din bară apelează `toggleEnabled()`.
- **În `Service.qml`**:
  - Când `enabled: false`, `btMonitorTimer` și `weatherRefreshTimer` sunt oprite, orice numărătoare inversă de grație este anulată, iar ecranul de blocare (`WlSessionLock` + PAM parolă/amprentă) continuă să funcționeze normal pentru blocarea manuală (`Super+L` / *Blochează acum*).

### D. Cyber Security Lock Screen HUD, Ceas & Vreme și Timp Stingere Ecran 1h
- **Timp de 1 oră până la închiderea ecranului (`lockScreenTimeoutSec: 3600`)**:
  - Când sesiunea intră în Lock Screen (atât la blocarea manuală prin *Lock Now* / `Super+L`, cât și la blocarea automată prin Bluetooth, indiferent dacă `btEnabled` / `enabled` este `true` sau `false`), `armBlankTimer()` și `idleBlankTimer` din `Service.qml` mențin ecranul aprins timp de **1 oră (`3600s` = `3600000 ms`)** implicit în loc de 5 secunde.
  - Apelul `ShellIpc.lock()` ignoră re-apelurile imediate în primele `1500 ms` după `beginLock()`, astfel încât scriptul `omarchy system lock` să nu declanșeze din greșeală `noteSleepRequested()` (care ar fi scurtat timerul la 5 secunde).
  - Utilizatorul poate schimba durata direct din `Panel.qml`: **`1 min` (`60`)**, **`15 min` (`900`)**, **`30 min` (`1800`)**, **`1 oră` (`3600`)** sau **`Niciodată` (`0`)**.
  - Dacă ecranul ajunge să se stingă după expirarea timpului (`runBlank()`), proprietatea `screenBlanked` devine `true` și oprește temporar animația `Canvas` și ceasul pentru a consuma **0% CPU/GPU** cât timp monitorul este stins; la orice mișcare de mouse sau tastă (`runWake()`), `screenBlanked` revine la `false`.
- **Grafica Animată Cyber Security (`CyberSecurityHud.qml`)**:
  - Desenată vectorial pe `Canvas` (~28 FPS):
    1. Glow radial subtil în centrul ecranului.
    2. Inel exterior cu 72 de gradații de telemetrie în rotație lentă.
    3. 4 arce criptografice contra-rotative.
    4. Scut hexagonal în jurul zonei centrale de autentificare + marcaje de încadrare (brackets).
    5. Fascicul radar laser rotativ (18 sectoare gradate) care iluminează dinamic o constelație de 12 noduri de securitate interconectate.
    6. Telemetrie live în colțurile de jos: starea canalului HCI (`AUTH+ENCRYPT (0x0006)` + procentul semnalului) și starea monitorului anti-intruși (`INTRUSION MONITOR`).
  - Paletă de culori reactivă:
    - **Emerald & Cyan (`#10B981` / `#06B6D4`)** când telefonul este conectat și verificat criptografic.
    - **Cyan & Albastru (`#06B6D4` / `#3B82F6`)** când caută telefonul în perimetru.
    - **Roșu & Portocaliu de Alertă (`#EF4444` / `#F97316`)** + rotație accelerată când cineva a introdus o parolă greșită (`failedAttempts > 0`).
- **Ceas & Vreme Transparentă (`LockView.qml` & `bin/proximity-lock-bt`)**:
  - Ceas digital `HH:mm` (`64px` bold) + insignă `:ss` cu secundele în timp real + data completă formatată conform limbii active din Omarchy (`Qt.locale(Commons.I18n.formatLocale)`).
  - Card meteo (`lockWeatherCard`) sub dată cu **fundal 100% transparent** (`color: "transparent"`, contur subtil cyan `Qt.rgba(0.02, 0.71, 0.83, 0.25)`), astfel încât wallpaper-ul și radarul Cyber HUD rămân vizibile prin el.
  - **Locație implicită București (`DEFAULT_SETTINGS["weatherCity"] = "București"`)**:
    1. Include dicționarul rapid `KNOWN_CITY_COORDS` pentru București (`44.4268, 26.1025`) și principalele orașe din România, rezolvând coordonatele instantaneu și păstrând denumirea cu diacritice (`"București"`).
    2. Pentru alte orașe introduse în `settings.weatherCity`, folosește Open-Meteo Geocoding API (`https://geocoding-api.open-meteo.com/v1/search?language=ro`).
    3. Interoghează `https://api.open-meteo.com/v1/forecast` și salvează rezultatul în cache-ul local `~/.config/omarchy/proximity-lock-weather-cache.json` (TTL 15 minute).

### E. Încercări eșuate de deblocare (`intruderDeterrenceCard`) — FĂRĂ parolă (din 1.5.0)
- Review Marketplace (2026-11-20, severitate înaltă): parola tastată NU are voie să iasă din fluxul PAM. Nu o citi, nu o afișa, nu o salva, nici mascată, nici parțial. Nu readuce `intruderPasswordDisplay`/`intruderStorePassword`.
- `submitPassword()` păstrează parola doar în `pendingPassword` (pentru `passwordPam.respond`), ștearsă imediat ce PAM răspunde.
- `PamResult.Failed`/`MaxTries` → `handlePasswordFailure()`: crește `failedAttempts`, creează `{id,timestamp,timeShort,dateShort,attempt,deviceState}` și apelează `proximity-lock-bt log-intruder <nr_încercare> <present|away>`.
- Eroare PAM (`onError`, `PamResult.Error`/`PermissionDenied`) → `handleAuthError()`: mesaj `lock.authError`, NU se numără, NU se înregistrează ca intruziune (poate apărea cu parola corectă).
- Lock screen: HUD-ul `intruderDeterrenceCard` arată „Încercarea nr. N" + ora + nota „Nicio parolă nu se păstrează"; încercările anterioare ca pastile compacte.
- Helperul scrie `proximity-lock-intruders.json` (0600, max 50, `version: 2`) și curăță la citire intrările vechi care aveau `password`/`masked`.

### F. Cele 4 Panouri Statice „Floating HUD” Extinse pe Lock Screen (`LockView.qml`, `fetch_and_cache_threat_intel` & `collect_system_telemetry`)
- Pe ecranul blocat sunt afișate **4 HUD-uri plutitoare statice extinse (`width: Math.min(460, Math.round(parent.width * 0.30))`, câte 6 elemente per panou)** în toate cele 4 colțuri ale ecranului, delimitate de linii orizontale fine cu gradient (`Gradient.Horizontal`) și pastile rotunjite (`radius: height / 2`):
  1. **Stânga-Sus (`sansStormCard` — SANS Internet Storm Center — 6 Porturi)**:
     - Nivelul global de alertă `SANS INFOCON` și topul celor mai atacate **6 porturi** la nivel mondial (`https://isc.sans.edu/api/topports/records/6?json`, ex. `22/SSH`, `8080/HTTP-PROXY`, `8000/HTTP-ALT`, `23/TELNET`, `443/HTTPS`, `3389/RDP`), cu bare statice de intensitate.
  2. **Dreapta-Sus (`systemTelemetryCard` — Telemetrie Hardware în Timp Real — 6 Rânduri)**:
     - Colectată direct din `/proc` și `/sys` în `collect_system_telemetry()` (`bin/proximity-lock-bt`) și actualizată la fiecare ~2.2 secunde prin `proximity-lock-bt status`:
       1. **Procesor (CPU)**: Model (`AMD Ryzen 7 7735HS`), frecvență live în GHz (`/sys/devices/system/cpu/cpu*/cpufreq/scaling_cur_freq`), temperatură `k10temp` (`°C`), procent real de utilizare calculat din delta `/proc/stat` și număr de nuclee (`16`).
       2. **Memorie RAM (DDR5)**: Memorie utilizată / totală în GB și `%` (`/proc/meminfo`) + temperatura senzorului DDR5 `spd5118` (`°C`).
       3. **Placă Video (GPU Radeon)**: Procentul de încărcare live (`/sys/class/drm/card*/device/gpu_busy_percent`) + temperatura `amdgpu` (`°C`).
       4. **Stocare NVMe (`/` Root)**: Spațiu ocupat / total în GB și `%` (`os.statvfs("/")`) + temperatura senzorului `nvme` (`°C`).
       5. **Pastilă Termică & Ventilatoare**: Rezumat `CPU °C • GPU °C • NVMe °C • Ventilator RPM` (`/sys/class/hwmon/hwmon*/fan*_input`), care devine roșie de alertă dacă temperatura CPU depășește `80°C`.
       6. **Pastilă Alimentare, Swap & Uptime**: Procent baterie + stare (`/sys/class/power_supply/BAT*`), Swap utilizat (GB) și timpul de funcționare (`Uptime` din `/proc/uptime`).
  3. **Stânga-Jos (`threatIntelCard` — Alerte CVE Vulnerabilități — 6 Alerte CVE)**:
     - Ultimele **6 vulnerabilități CVE** verificate la nivel mondial (`https://api.github.com/advisories?per_page=6&type=reviewed`, `max_bytes=131072`), afișate curat și static în pastile rotunjite cu insignă de severitate (`CRITICAL`, `HIGH`, `MEDIUM`, `LOW`).
  4. **Dreapta-Jos (`c2ShieldCard` — Scut Botnet C2 & Conexiuni Externe Verificate — 6 Conexiuni)**:
     - **Mecanismul de verificare (Cross-Check cu PC-ul local)**:
       1. Descarcă lista de IP-uri C2 active la nivel global de pe `feodotracker.abuse.ch/downloads/ipblocklist_recommended.json` (până la 200 de IP-uri reținute în `c2Ips` + mapare `ip -> malware (ip:port [country])`).
       2. Scanează în timp real conexiunile TCP externe active de pe PC prin `ss -tnH state established` (`inspect_local_active_sockets()`, până la 128 conexiuni inspectate și 8 mostre unice salvate în `socketSamples`, dintre care **6 conexiuni** sunt afișate în UI).
       3. Compară fiecare IP extern activ de pe PC cu setul `c2Ips` (atât la descărcarea feed-ului, cât și în timp real la apelurile din interiorul ferestrei de cache de 15 minute).
     - **Afișare inteligentă a pastilei C2 (`threatC2Alert` / `c2Matches`)**:
       - **Când PC-ul este curat (`c2Matches == 0`, `threatC2Alert == false`)**: Pastila are culoare **cyan/neutră** (`#67E8F9`, fundal `Qt.rgba(0.02, 0.71, 0.83, 0.12)`), iconița de scut `󰛳` și indică explicit că este un eșantion din lista neagră globală (`threat.c2BlockedRow`: *„Listă Neagră Globală (abuse.ch): QakBot (...)”* / *„Global Blocklist (abuse.ch): ...”*).
       - **DOAR când există o conexiune C2 reală pe PC (`c2Matches > 0`, `threatC2Alert == true`)**: Pastila și titlul devin **roșii de alertă** (`#FCA5A5` / `#EF4444`, iconița `󰀦`), `c2Sample` este înlocuit automat cu IP-ul C2 real detectat pe PC și se afișează alerta `threat.c2Alert` (*„ALERTĂ C2 PE PC: X conexiuni suspecte! (...)”*).

### G. Sistem Multilingv în 6 Limbi + Selector Live în Meniul Pluginului (`PluginTranslations.qml` & `i18n/*.json`)
- Deoarece componenta nativă Omarchy `Commons.Translations` este legată exclusiv de limba globală a sistemului (`I18n.language`), pluginul include propria componentă reactivă **`PluginTranslations.qml`**:
  - Acceptă `property string overrideLanguage: "auto"` și suportă **6 limbi complete**:
    1. **Română (`ro`)** — `i18n/ro.json` (`ro_RO`)
    2. **Engleză (`en`)** — `i18n/en.json` (`en_US`)
    3. **Franceză (`fr`)** — `i18n/fr.json` (`fr_FR`)
    4. **Maghiară (`hu`)** — `i18n/hu.json` (`hu_HU`)
    5. **Germană (`de`)** — `i18n/de.json` (`de_DE`)
    6. **Spaniolă (`es`)** — `i18n/es.json` (`es_ES`)
    7. **Auto (`auto`)** — urmează automat limba Omarchy (`Commons.I18n.language`), cu fallback pe `en.json`.
  - În `Panel.qml`, sub antetul principal se află **bara de pastile (Pill Bar) pentru selectarea limbii**, care apelează `proximity-lock-bt set language <code>` și actualizează instantaneu (în timp real, fără restart) textele din `Panel.qml`, `BarWidget.qml`, `Service.qml` și `LockView.qml` (inclusiv formatarea datei prin `Qt.locale(strings.formatLocale)`).

### H. Auto-Deblocare Bluetooth (`rfkill` + `bluetoothctl`) la Reconectare
- Comanda `bin/proximity-lock-bt reconnect` (`cmd_reconnect`) execută automat `rfkill unblock bluetooth` și `bluetoothctl power on` înainte de a apela `Connect` prin D-Bus pe dispozitivul înregistrat, prevenind blocarea adaptorului Bluetooth după suspend/resume.

### I. Integrare Cheie Fizică FIDO2 / U2F (`YubiKey`), Card Info Structurat și Animații Holografice (`Service.qml`, `LockView.qml`, `CyberSecurityHud.qml`, `Panel.qml`, `bin/proximity-lock-bt`)
- **Detecție Hardware FIDO2 Zero-Latency prin `sysfs` (`collect_fido2_status()` în `bin/proximity-lock-bt`)**:
  - Inspectează direct descriptorii HID din `/sys/class/hidraw/hidraw*/device/report_descriptor` pentru pagina standard FIDO Alliance **`0xF1D0` (`\x06\xd0\xf1`)** + metadatele `HID_NAME` și `HID_ID` din `uevent` (ex. `Yubico YubiKey OTP+FIDO+CCID`, `1050:0407`), fără a deschide `/dev/hidraw*` (astfel încât nu blochează și nu interferează niciodată cu sesiunea activă `pam_u2f`).
  - Verifică serviciul PAM `/etc/pam.d/omarchy-lock-fido2` și credențialele din `/etc/fido2/fido2` (inclusiv prezența credențialelor `+presence` fără PIN pentru deblocare printr-o singură atingere).
- **Blocare Instantanee la Scoaterea Cheii FIDO2 din USB (`fidoLockOnUnplug: true`)**:
  - `fidoWatchTimer` (`850ms` în `Service.qml`) monitorizează în timp real prezența fizică a cheii FIDO2 (chiar și atunci când modul Bluetooth este oprit).
  - În secunda în care cheia FIDO2 este scoasă din portul USB, sesiunea intră **instantaneu** în Lock Screen-ul Proximity Lock (fără timp de grație) și înregistrează evenimentul în jurnalul de activitate.
- **Comportament la „Lock Now” Manual și când Telefonul este Deconectat (`fidoRequirePhone: false` implicit)**:
  1. **La apăsarea manuală pe „Blochează acum” (`Lock Now` / `Super+L`)**: Sesiunea intră în Lock Screen cu `manualLockHold = true` (împiedicând auto-deblocarea Bluetooth accidentală), dar **cheia fizică FIDO2 rămâne 100% activă și autorizată** — utilizatorul poate intra oricând înapoi în sistem printr-o simplă atingere pe stick-ul FIDO2.
  2. **Când stick-ul FIDO2 este conectat în USB, dar telefonul NU este conectat**: Implicit (`fidoRequirePhone: false`), cheia FIDO2 funcționează **independent** și permite deblocarea prin atingere chiar și fără telefon. Dacă Bluetooth Proximity Lock era activat, deblocarea cu stick-ul FIDO2 fără telefon activează automat **Smart Pause** (`finishUnlock(false)`), prevenind re-blocarea în buclă după expirarea timpului de grație Bluetooth.
  3. **Mod opțional 2FA Proximitate (`fidoRequirePhone: true`)**: Poate fi activat oricând din `Panel.qml` (*„Protecție cheie uitată — Cere telefonul în perimetru”*); când este activat și utilizatorul pleacă cu telefonul uitând cheia în PC, cheia FIDO2 este dezactivată pe Lock Screen (cu excepția blocării manuale *Lock Now*).
- **Card Info FIDO2 Structurat pe 2 Rânduri (Zero Text Overflow) pe Lock Screen și în Panou**:
  - Pe **Lock Screen (`fidoStatusPill` în `LockView.qml`)**: În locul unei singure linii lungi care ar putea depăși chenarul, afișează un **Card Info Cyber-HUD structurat pe 2 rânduri** (`radius: 22`, `clip: true`, linie superioară fină în gradient orizontal și rază de lumină `fidoReadyShimmer`):
    - **Rândul 1 (Header)**: Orb circular cu iconița cheii `󰌆` pulsând + Titlul cu modelul hardware (`CHEIE FIDO2 INTRODUSĂ • Yubico YubiKey...`) ancorat strict la stânga badge-ului (`elide: Text.ElideRight`) + **Badge Capsulă de Acțiune** în dreapta cu LED pulsatoriu (`● APASĂ PE CHEIE` / `BLOCATĂ 2FA` / `LIPSĂ USB`).
    - **Rândul 2 (Instrucțiune)**: Textul explicativ (*„Atinge senzorul cheii FIDO2 din portul USB pentru a intra instant în sistem”*) cu `wrapMode: Text.WordWrap`, perfect încadrat în interiorul cardului.
  - În **HUD-ul de Telemetrie Hardware (Dreapta-Sus pe Lock Screen)**: Include a 7-a pastilă dedicată stării live a portului USB FIDO2 (`CHEIE FIDO2: INTRODUSĂ • Yubico YubiKey • ACTIVĂ`).
  - În **Panoul din bară (`Panel.qml`)** și în **Tooltip-ul iconiței din bară (`BarWidget.qml`)**: Secțiune dedicată `CHEIE FIZICĂ FIDO2 / U2F (HARDWARE KEY)` cu orb icon, nume hardware + `vendor:product` (`1050:0407 • /dev/hidraw*`), badge de stare și cele 3 comutatoare FIDO2, ancorate cu `anchors.left` / `anchors.right` și `WordWrap` pentru a nu depăși niciodată chenarul.
- **Animații Holografice la Introducerea Stick-ului FIDO2 și la Intrarea în Sistem**:
  1. **La introducerea stick-ului FIDO2 în USB (`fidoInsertedAnim` & `fidoInsertedFlash`)**:
     - Radarul `CyberSecurityHud.qml` emite o **undă de șoc dublă** (două inele concentrice **Emerald `#10B981` & Cyan `#22D3EE`** care se propagă din centrul scutului hexagonal), comută paleta radarului în verde smarald și activează un inel interior care „respiră” sincronizat cu cheia.
     - Cardul FIDO2 execută un puls elastic (`0.96 -> 1.045 -> 1.0`) cu iluminare smarald a conturului.
  2. **La atingerea cheii FIDO2 și reintrarea în sistem (`fidoUnlockOverlay` & `fidoUnlockBurst`)**:
     - La confirmarea criptografică `PamResult.Success`, radarul accelerează și declanșează o **explozie radială de lumină smarald-cyan (`fidoUnlockBurst`)**, iar în centrul ecranului apare capsula holografică de confirmare (`fidoUnlockCelebrationCard`) cu lacătul deschis (`BrandMark`) și mesajul **`󰌆 CHEIE FIDO2 VERIFICATĂ CRIPTOGRAFIC — Acces autorizat • Se deschide sesiunea...`** timp de `620ms` înainte de deschiderea fluidă a desktopului.

---

## 3. Comenzile CLI ale Helperului `bin/proximity-lock-bt`

```bash
# Returnează JSON complet: adapter, enrolled, pairedDevices, settings, intruders, weather, threatIntel, systemTelemetry, fido2
bin/proximity-lock-bt status

# Returnează rapid (zero-latency sysfs HID 0xF1D0) doar starea cheii fizice FIDO2 / U2F
bin/proximity-lock-bt fido

# Înregistrează un telefon asociat în BlueZ și îi calculează amprenta SHA-256
bin/proximity-lock-bt enroll <AA:BB:CC:DD:EE:FF>

# Elimină telefonul înregistrat
bin/proximity-lock-bt unenroll

# Forțează reconectarea D-Bus la telefonul înregistrat
bin/proximity-lock-bt reconnect

# Comută starea globală enabled (true <-> false)
bin/proximity-lock-bt toggle

# Modifică o setare (enabled, autoLock, autoUnlock, distanceLock, graceSeconds,
# distancePreset, unlockMinPreset, reconnectIntervalSec, notifications,
# cyberHud, lockScreenTimeoutSec, weatherCity, language,
# fidoEnabled, fidoLockOnUnplug, fidoRequirePhone)
bin/proximity-lock-bt set <key> <value>

# Înregistrează o tentativă eșuată de autentificare (permisiuni 0600, fsync pe disc)
bin/proximity-lock-bt log-intruder "<nr_incercare>" "<away|present>"

# Șterge jurnalul tentativelor eșuate de autentificare
bin/proximity-lock-bt clear-intruders

# Actualizează cache-ul meteo București și telemetria de securitate live (--force ignoră TTL-ul de 15 minute)
bin/proximity-lock-bt weather [--force]
```

---

## 4. Fișierele de Configurare și Stare (în `~/.config/omarchy/`, permisiuni `0600`)

| Fișier | Variabilă Env Override (pt. teste) | Rol |
|--------|------------------------------------|-----|
| `proximity-lock-device.json` | `PROXIMITY_LOCK_DEVICE_FILE` | Datele telefonului înregistrat (`address`, `name`, `addressType`, `modalias`, `deviceClass`, `fingerprint`, `enrolledAt`) |
| `proximity-lock-settings.json` | `PROXIMITY_LOCK_SETTINGS_FILE` | Preferințele utilizatorului (`enabled`, `autoLock`, `autoUnlock`, `distanceLock`, `graceSeconds`, `distancePreset`, `cyberHud`, `lockScreenTimeoutSec`, `weatherCity: "București"`, `language: "ro"`, `notifications`) |
| `proximity-lock-intruders.json` | `PROXIMITY_LOCK_INTRUDERS_FILE` | Ultimele 50 de încercări eșuate (`timestamp`, `attempt`, `deviceState`). Fără parole. |
| `proximity-lock-weather-cache.json` | `PROXIMITY_LOCK_WEATHER_FILE` | Cache-ul meteo Open-Meteo (`city: "București"`, `tempC`, `feelsLikeC`, `humidity`, `windKmh`, `weatherCode`, `icon`, `conditionKey`, `updatedAt`) |
| `proximity-lock-threat-cache.json` | `PROXIMITY_LOCK_THREAT_FILE` | Cache-ul de telemetrie cibernetică live (`infocon`, `c2Count`, `c2Sample`, `c2Matches`, `c2Ips`, `activeSockets`, `socketSamples` [8], `topPorts` [6], `advisories` CVE [6], `updatedAt`) |

---

## 5. Lista Fișierelor din Proiect

| Fișier | Rol |
|--------|-----|
| `manifest.json` | Manifestul oficial (`schemaVersion: 1`, `id: "samara-hub-ro.proximity-lock"`, `version: "1.6.1"`) |
| `PluginTranslations.qml` | Motorul reactiv de traduceri cu suport `overrideLanguage` (`auto`, `ro`, `en`, `fr`, `hu`, `de`, `es`) și `formatLocale` dedicat |
| `BrandMark.qml` | Iconița vectorială (lacăt verde `#22C55E` când e activat / roșu `#EF4444` când e dezactivat, cu verigă dinamică și gaură de cheie decupată) |
| `CyberSecurityHud.qml` | Grafica animată de securitate cibernetică de pe Lock Screen (radar criptografic, noduri orbitale, scut hexagonal și telemetrie HCI live) |
| `Service.qml` | Serviciul principal: `WlSessionLock`, PAM (`omarchy-lock-password`, `omarchy-lock-fingerprint`), monitorizare Bluetooth, timeout ecran 1h, captură tentative intruși, meteo București, telemetrie `threatIntelData`, telemetrie hardware `systemTelemetryData`, sincronizare limbă `pluginLanguage` și **Smart Pause** |
| `LockView.qml` | Interfața ecranului de blocare în stil *Floating HUD* fără casete dreptunghiulare (Ceas & Vreme plutitoare pe București, câmp parolă + amprentă, pastila Bluetooth, Hero Pill în prim-plan pentru parola încercată de intrus și cele 4 HUD-uri plutitoare: SANS Top Ports [Stânga-Sus], Telemetrie Hardware Live [Dreapta-Sus], Alerte CVE [Stânga-Jos] și Scut Botnet C2 [Dreapta-Jos]) |
| `BarWidget.qml` | Widgetul din bara Omarchy (`BarIconButton` cu `BrandMark` verde=activat / roșu=dezactivat, click dreapta pentru toggle și etichetă de countdown `5s...`) |
| `Panel.qml` | Panoul de control rafinat cu pastile rotunjite (`radius: height / 2`), selector de limbă în timp real (6 limbi + Auto), buton Activare/Dezactivare, opțiuni Cyber HUD / 1h timeout / meteo și jurnalul cu parolele încercate de intruși |
| `Bridge.js` | Singleton `.pragma library` pentru comunicarea sigură `Service.qml` <-> `BarWidget.qml` / `Panel.qml` |
| `ProximityModel.js` | Funcții pure pentru netezire EMA a semnalului, zone de distanță, formatare dată/oră și sanitizare text |
| `FingerprintModel.js` | Logica de retry/backoff pentru senzorul de amprentă |
| `poster.sh` | Extragerea și cache-uirea frame-ului de fundal pentru wallpapere video pe lockscreen |
| `bin/proximity-lock-bt` | Helperul Python 3 + BlueZ D-Bus + Linux Kernel HCI + auto-deblocare `rfkill`/`bluetoothctl` + Meteo București + Live Threat Intel (SANS InfoCon, Feodo Botnet C2, GitHub CVE) + Telemetrie Hardware Live (`/proc` & `/sys`) + Jurnal Intruși |
| `bin/install.sh` | Scriptul de instalare locală și activare în `~/.config/omarchy/plugins/samara-hub-ro.proximity-lock` |
| `i18n/ro.json`, `i18n/en.json`, `i18n/fr.json`, `i18n/hu.json`, `i18n/de.json`, `i18n/es.json` | Cataloagele complete de traduceri în 6 limbi (Română, Engleză, Franceză, Maghiară, Germană, Spaniolă) |
| `tests/test_proximity_lock.py` | Suite de teste unitare (MAC, SHA-256 fingerprint, RSSI, toggle, setarea limbii, consistența celor 6 fișiere `i18n/*.json`, jurnal intruși, meteo București, sanitizare Threat Intel, colectare Telemetrie Hardware, permisiuni `0600`) |

---

## 6. Reguli de Siguranță UI & Animații Omarchy Respectate

1. **Protecție RichText / AutoText**: Toate elementele `Text` din `BarWidget.qml`, `Panel.qml`, `LockView.qml` și `CyberSecurityHud.qml` setează explicit `textFormat: Text.PlainText`.
2. **Sanitizare strictă**: Toate șirurile externe (nume Bluetooth, parole încercate de intruși, nume de orașe meteo, alerte CVE și semnături C2) trec prin `ProximityModel.safeText(value, maxLen)` în QML și `sanitize_text(value, max_len)` în Python (elimină caracterele de control `U+0000..U+001F`, `U+007F..U+009F`, `U+2028`, `U+2029` și limitează lungimea).
3. **Acces Rețea Limitat și Sigur**: Interogările HTTPS pentru meteo (`geocoding-api.open-meteo.com`, `api.open-meteo.com`) și pentru securitate (`isc.sans.edu`, `api.github.com/advisories`, `feodotracker.abuse.ch`) folosesc exclusiv `https://`, timeout de `2.2s–2.8s` și limită de răspuns de `16–128 KB` (`safe_https_json` / `safe_https_json_any`).
4. **Animații conforme Omarchy (`Style.duration`)**: Toate animațiile QML folosesc `Style.duration(ms)` (sub `300ms`), curbe `Style.easeOut` / `Easing.OutCubic` și scalare de la `0.96` (niciodată de la `0`).
5. **Reîncărcarea Serviciilor `keepLoaded: true`**: Deoarece `manifest.json` declară `"keepLoaded": true`, `omarchy-shell shell rescanPlugins` nu distruge instanța activă `Service.qml` / `LockView.qml`. După orice modificare în `Service.qml` sau `LockView.qml`, trebuie rulat `omarchy restart shell` pentru a reîncărca serviciul de Lock.

---

## 7. Checklist pentru Claude Code la Publicarea pe GitHub & Omarchy Marketplace

1. **Verificare teste înainte de commit**:
   ```bash
   python3 tests/test_proximity_lock.py -v
   ```
2. **Generare `preview.png` pentru Marketplace**:
   - Poți folosi `omarchy-shell lock preview` sau `omarchy-shell shell summon samara-hub-ro.proximity-lock '{}'` și salva captura în `preview.png` în rădăcina repo-ului (fără date personale reale în screenshot).
3. **Inițializare Git & Push**:
   - Creează `.gitignore` (ignoră `__pycache__/`, `*.pyc`, `.DS_Store`, `*.bak*`).
   - Asigură-te că `bin/proximity-lock-bt`, `bin/install.sh` și `poster.sh` au bitul executabil (`chmod +x`) în indexul Git (`git update-index --chmod=+x ...`).
   - Inițializează repo-ul, creează commit-ul (`v1.4.0`) și urcă pe GitHub sub contul `samara-hub-ro`.
4. **Înregistrare în Omarchy Marketplace**:
   - Verifică faptul că `manifest.json` are `"id": "samara-hub-ro.proximity-lock"`, `"version": "1.6.1"`, `"author": "samara-hub-ro"`, `"license": "MIT"`, iar `preview.png` există în rădăcină.

---

## 8. v1.4 (dev) — Arhitectură adăugată de Claude Code (2026-11-20)

**Citește întâi `docs/MANUAL.md`.** Reguli de proiectare ale pluginului (valabile pentru orice modificare):

1. **Portabil prin detectare.** Nimic nu se presupune (distro, GPU, baterie, firewall, Bluetooth, Tailscale, docker).
   Ce lipsește => rând `na` (neutru), niciodată alertă. Fără root. Fără scrieri în sistem; doar fișierele proprii de stare (`0600`).
2. **Fail-closed unde contează.** RSSI necunoscut nu deblochează. Lista botnet indisponibilă => „neverificat", nu „curat". Expunerea nu se învață automat.
3. **Fără date inventate.** Un feed căzut => `offline`/gol, niciodată cifre de umplutură.
4. **Parola e mereu calea de deblocare** și nu depinde de nicio funcție nouă.
5. **Orice modificare a `Service.qml`/`LockView.qml` se testează cu `~/omarchy_plugins/proximity-lock-rescue` pregătit** (lock-ul acesta înlocuiește `omarchy.lock`).

Module noi în `bin/` (toate stdlib, testate în `tests/test_posture.py`):
- `proximity_common.py` — căi de config, scriere atomică 0600, sanitizare.
- `proximity_posture.py` — cele 7 categorii (`def cfg dev exp net ai priv`), baseline, vitals (GPU/NVMe/baterie), cache lent cu refresh în fundal. Comandă: `proximity-lock-bt posture` (~0,3 s).
- `proximity_journal.py` — jurnal înlănțuit cu hash (`journal`, `journal-verify`, `journal-add`). **Nu stochează parole.**
- `proximity_evidence.py` — fotografie opțională a intrusului (`intruderPhoto`, implicit oprit), `capture-evidence <id>`.

Setări noi: `discreetMode context postureEnabled postureIntervalSec postureCategories aiProcessNames watchExtraFiles netIgnoreProcesses intruderPhoto cameraDevice`.

Decizii ale proprietarului (nu le schimba fără întrebare): parola tastată nu este citită, afișată sau salvată nicăieri (decis 2026-11-20 după review-ul Marketplace; ecranul arată doar ora, numărul încercării și starea telefonului). Parola nu apare niciodată în jurnalul înlănțuit; design „Presence Halo" (prototip: artifact din conversația de design); pluginul se va publica ulterior (NU publica fără cerere explicită).

Stadiu: motor de date + jurnal + fotografie + teste (45) **gata**; **urmează** interfața QML (Halo + Orbit + popup pe sectoare + raport de absență), traduceri, test live.
