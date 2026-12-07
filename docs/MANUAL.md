# Proximity Lock — Manual

> Stare: versiunea 1.4 dev, testată live. Versiunea în engleză: `docs/MANUAL.en.md`.
> Traducerile în franceză, maghiară, germană și spaniolă ale textelor noi sunt făcute automat și trebuie
> verificate de vorbitori nativi înainte de publicare.

## 1. Ce este

Proximity Lock înlocuiește ecranul de blocare Omarchy. Face trei lucruri:

1. **Blochează și deblochează după apropierea telefonului** (Bluetooth verificat criptografic), cu parolă,
   amprentă sau cheie FIDO2 ca alternative.
2. **Îți arată starea calculatorului** într-un singur instrument curat: Halo (telefonul) înconjurat de
   7 sectoare (Apărare, Configurare, Dispozitive, Expunere, Trafic, Agenți AI, Confidențialitate).
3. **Ține un jurnal** al încercărilor eșuate și al evenimentelor importante, opțional cu o fotografie.

Parola rămâne **mereu** calea de deblocare. Nimic din acest plugin nu o poate dezactiva.

## 2. Instalare, actualizare, dezinstalare

```bash
bin/install.sh        # leagă pluginul în ~/.config/omarchy/plugins și activează-l
```

`install.sh` **dezactivează celelalte plugin-uri de blocare** (inclusiv `omarchy.lock`), pentru că Omarchy
poate folosi doar unul. Înainte face o copie a `shell.json`.

**Salvare (dacă ceva nu merge):** din orice terminal, inclusiv `Ctrl+Alt+F3`:

```bash
proximity-lock-rescue status              # ce lock e activ
proximity-lock-rescue to-omarchy-lock     # revii la lock-ul oficial Omarchy
```

> Nu rula `omarchy restart shell` și nu schimba versiunea pluginului fără să ai un terminal de rezervă deschis.

## 3. Cum se citește ecranul

- **Halo (inelul din mijloc):** distanța telefonului. Raza = distanța, forma = ultimul minut de semnal,
  punctul luminos = „acum".
- **Cele 7 sectoare din jur:** starea calculatorului. Verde = în regulă, galben = de verificat, roșu = urgent.
  Dacă totul e bine, ecranul nu spune nimic în plus. Dacă nu, o frază spune ce.
- **Click pe un sector:** deschide toate verificările din acea temă.
- **Raportul de absență** (coloană în stânga inelului): ce s-a întâmplat cât ai lipsit, dacă ecranul a fost blocat
  peste un minut. Încercări de parolă, USB noi, porturi expuse, programe noi în rețea, fișiere schimbate.
- **Linia de hardware** (sus): CPU, GPU-uri, NVMe, RAM, baterie. Apare doar după verificare.
- **Mod discret:** un străin vede doar inelul. Starea calculatorului apare numai după ce telefonul înrolat e
  verificat (sau după cheia FIDO). În contextul „Public" rămâne ascunsă mereu.

### Iconița din bară și panoul

- **Iconița** este un scut cu un simbol înăuntru: **cheie** cât telefonul nu e verificat, **bifă** când e verificat.
  Verde = pornit, chihlimbar = numărătoare inversă înainte de blocare, roșu tăiat = oprit. Click stânga deschide panoul,
  click dreapta sau mijloc pornește/oprește pluginul. Animațiile (inel care respiră, punct care orbitează, arc de căutare)
  se opresc din **Ecran → Mișcare redusă**.
- **Panoul** are cinci pagini: **Prezență** (telefon, reguli de blocare, cheie FIDO2), **Ecran** (design, limbă, mod discret,
  context, raport, hardware, sămânța SAMARA), **Securitate** (sectoarele, „Acceptă starea curentă", liste personalizate),
  **Jurnal** (parole greșite, fotografie, evenimente, verificarea integrității) și **Despre**.
- **SAMARA:** o sămânță mică cade, prinde rădăcini și crește într-un pom, la nesfârșit, în pagina **Despre** și, discret
  (60% opacitate), în colțul ecranului blocat. Se poate opri din **Ecran → Sămânța SAMARA în colț**.

### Alerte: „Văzut"

Într-un sector, rândurile cu avertisment (fișier schimbat, USB nou, port deschis, program nou, rețea Wi-Fi nouă) au
butonul **Văzut**. Apăsat, lucrul respectiv devine „normalul" tău, alerta dispare, iar în jurnalul înlănțuit rămâne
notată „Alertă văzută" cu ora. **Văzut toate (N)** face același lucru pentru tot sectorul. Nu poți marca drept văzute
potrivirile cu lista botnet și verificările neverificate.

## 4. Cele 7 sectoare: ce verifică și de ce are nevoie

Principiu: **se detectează ce există, nu se presupune nimic.** Ce lipsește apare ca „indisponibil" (neutru),
niciodată ca alertă. Nimic nu cere root. Nimic nu modifică sistemul.

| Sector | Ce verifică | Are nevoie de | Dacă lipsește |
|---|---|---|---|
| **Apărare** | firewall activ, disc criptat, Secure Boot (informativ), update-uri, CVE pe pachetele tale, ultimul snapshot | `systemctl` (ufw / firewalld / nftables), `lsblk`, `checkupdates` sau `apt`, `arch-audit` (opțional), `snapper` (opțional) | rândul e „indisponibil" |
| **Configurare** | fișiere sensibile: PAM-ul lock-ului, `~/.ssh`, `.bashrc` și alte fișiere de pornire, pornirea automată, `crontab`, **codul pluginului** | doar citire de fișiere | — |
| **Dispozitive** | USB (nou = avertisment), Bluetooth conectat, Wi-Fi (deschis = urgent, rețea nouă = avertisment), Tailscale | sysfs, `bluetoothctl`, `nmcli`, `tailscale` (toate opționale) | rândul lipsește |
| **Expunere** | porturi deschise spre Wi-Fi/LAN (porturile sensibile ca 3306 sunt roșii) | `ss` | sectorul e „indisponibil" |
| **Trafic** | conexiuni active pe aplicație, program nou în rețea, comparare cu lista botnet Feodo | `ss`; lista Feodo vine din cache-ul pluginului | fără listă: „neverificat", niciodată „curat" |
| **Agenți AI** | claude, codex, ollama, hermes etc. și ce porturi deschid | doar `/proc` și `ss`; lista de nume e configurabilă (`aiProcessNames`) | „niciun agent pornit" |
| **Confidențialitate** | microfon folosit, cameră folosită, ecran partajat | `pactl`, `pw-dump`, `/dev/video*` | rândul e „indisponibil" |

**Linia de hardware** (sus, doar după verificare): CPU, GPU-uri (AMD / NVIDIA / Intel), discuri NVMe, RAM, baterie.
Un GPU NVIDIA aflat în repaus **nu este trezit** (ar consuma baterie pe laptopurile hibride).

Mașini fără baterie, fără GPU dedicat, fără Bluetooth sau fără rețea Wi-Fi funcționează la fel: rândurile
corespunzătoare dispar.

## 5. „Normalul" tău: starea de referință (baseline)

La prima rulare, pluginul **învață** ce e normal pe calculatorul tău: dispozitivele USB conectate, rețeaua Wi-Fi,
programele care folosesc rețeaua și amprentele fișierelor urmărite. De atunci, orice diferență devine
**avertisment** până o accepți.

- **Expunerea nu se învață.** Un serviciu accesibil din rețea nu e niciodată „normal" automat. Îl accepți explicit.
- O **actualizare legitimă** a pluginului (versiune nouă în `manifest.json`) e recunoscută automat.
  Codul pluginului modificat **fără** schimbare de versiune apare roșu.
- Acceptare: `proximity-lock-bt posture-accept`. Resetare: șterge `~/.config/omarchy/proximity-lock-baseline.json`.
- **Limită:** dacă sistemul era deja compromis la prima rulare, starea compromisă devine „normală".
  Rulează prima dată pe un sistem de încredere.

## 6. Jurnalul

Sunt două fișiere diferite, cu scopuri diferite:

| Fișier | Conține | Parole |
|---|---|---|
| `proximity-lock-intruders.json` | ultimele 50 de încercări eșuate, afișate pe ecran și în panou | **niciodată**: doar ora, numărul încercării și starea telefonului |
| `proximity-lock-intruders.json.lock` | fișier de lock gol: orice scriere în fișierul de mai sus (log, ștergere, atașare poză) îl ia, ca scrierile să nu se suprapună | nimic |
| `proximity-lock-journal.jsonl` | evenimente: parolă greșită, fotografie, schimbări de setări, baseline acceptat | **niciodată** |

**Parolele greșite: ce se vede și ce se salvează.** Pluginul **nu citește, nu afișează și nu salvează niciodată**
parola tastată. Parola rămâne în fluxul de autentificare (PAM) și e ștearsă imediat ce PAM răspunde. O încercare
eșuată se înregistrează doar ca **ora, numărul încercării și starea telefonului**, iar ecranul blocat arată exact
asta („Încercarea nr. 3 · 12:34:07"). Efectul de descurajare rămâne: cel care încearcă vede că a fost înregistrat.

- **Eroare PAM ≠ parolă greșită.** Dacă serviciul de autentificare raportează o eroare tehnică (se poate întâmpla
  chiar cu parola corectă), pluginul afișează „Serviciul de autentificare a raportat o eroare", nu numără încercarea
  și nu o înregistrează ca intruziune.
- **Actualizare de la 1.4.x:** setările `intruderPasswordDisplay` și `intruderStorePassword` au dispărut. Intrările
  vechi din `proximity-lock-intruders.json` sunt curățate de parole la prima citire.
- Șterge jurnalul din panou sau cu `proximity-lock-bt clear-intruders`.

Jurnalul de evenimente este **înlănțuit**: fiecare intrare conține hash-ul celei dinainte, deci o intrare
modificată sau ștearsă se vede la verificare:

```bash
proximity-lock-bt journal-verify     # {"ok": true, "events": N, "head": "…"}
proximity-lock-bt journal 50         # ultimele 50 de evenimente
```

**Limită onestă:** lanțul detectează stricăciuni accidentale și modificări parțiale. Cine controlează tot contul
tău de utilizator poate rescrie întregul fișier consecvent. Pentru garanții mai bune, salvează periodic valoarea
`head` într-un loc la care atacatorul nu ajunge.

## 7. Fotografia intrușilor (opțional, oprită implicit)

```bash
proximity-lock-bt set intruderPhoto true
```

La fiecare parolă greșită se face **un singur cadru** cu camera web, salvat local în
`~/.config/omarchy/proximity-lock-evidence/` (director `0700`, fișiere `0600`, maximum 30). Nu se trimite nimic nicăieri.

- Are nevoie de `ffmpeg` sau `fswebcam` și de o cameră funcțională. Dacă lipsesc, jurnalul notează motivul
  (`no-capture-tool`, `no-camera`, `capture-failed`, `timeout`), fără erori.
- **LED-ul camerei se aprinde** în momentul capturii. Asta e intenționat.
- Camera se alege cu `cameraDevice` (`auto` sau un drum ca `/dev/video0`).
- **Legal:** fotografierea persoanelor poate fi reglementată în țara ta (de exemplu GDPR). Folosește funcția
  doar pe dispozitivul tău, în spațiul tău.

## 8. Setări

Se schimbă din panou sau cu `proximity-lock-bt set <cheie> <valoare>` (liste: JSON, ex. `'["def","net"]'`).

| Cheie | Implicit | Rol |
|---|---|---|
| `enabled`, `autoLock`, `autoUnlock`, `distanceLock` | vezi panou | comportamentul Bluetooth |
| `discreetMode` | `true` | ascunde starea calculatorului de cei neverificați |
| `context` | `auto` | `home` / `office` / `public` (public ascunde detaliile, fără deblocare automată) |
| `uiDesign` | `halo` | `classic` readuce ecranul de dinainte (plasă de siguranță, fără modificări de cod) |
| `postureEnabled` | `true` | oprește complet verificările de sistem |
| `postureIntervalSec` | `10` | cât de des se reîmprospătează (5–120). Rulează doar cât ecranul e blocat |
| `postureCategories` | toate 7 | alege sectoarele afișate |
| `aiProcessNames` | listă internă | numele tale de agenți AI / modele locale |
| `watchExtraFiles` | `[]` | fișiere în plus de urmărit |
| `netIgnoreProcesses` | `[]` | programe care nu trebuie să declanșeze „program nou în rețea" |
| `intruderPhoto`, `cameraDevice` | `false`, `auto` | fotografia (secțiunea 7) |
| `lockScreenTimeoutSec`, `language`, `weatherCity` | vezi panou | ecran / limbă / meteo |
| `fidoEnabled`, `fidoLockOnUnplug`, `fidoRequirePhone` | vezi panou | cheie FIDO2 |

## 9. Ce date ies din calculator

- **Meteo** (Open-Meteo) pentru orașul setat.
- **Fluxuri de threat intelligence**, cereri simple de citire folosite doar pentru comparare locală și linia de stare: lista botnet Feodo (abuse.ch), SANS Internet Storm Center (`isc.sans.edu`) și avizele de securitate GitHub (`api.github.com`).
- **Încredere Bluetooth:** înrolarea telefonului și acțiunea *reconectare* lucrează prin BlueZ: pot marca dispozitivul ca de încredere, îl pot împerechea sau reconecta și pot porni adaptorul. Eliminarea telefonului din panou anulează înrolarea; încrederea setată din setările Bluetooth ale sistemului se revocă de acolo.
- Nimic altceva. Starea calculatorului, jurnalul și fotografiile **nu părăsesc** mașina.

## 10. Depanare

| Simptom | Cauză probabilă | Ce faci |
|---|---|---|
| Combinația `Super+L` nu face nimic | în Omarchy blocarea e `Ctrl+Super+L` | folosește combinația corectă |
| Un sector e gri | instrumentul lipsește (vezi tabelul din secțiunea 4) | instalează-l sau ignoră |
| Sectorul Configurare e galben după ce ai schimbat ceva | e normal, e o diferență față de „normalul" tău | `posture-accept` după ce verifici |
| Sectorul Configurare e roșu pe „Lock screen files" | codul pluginului s-a schimbat fără versiune nouă | verifică ce s-a modificat; dacă e legitim, `posture-accept` |
| Rămân blocat | — | `Ctrl+Alt+F3`, login, `proximity-lock-rescue to-omarchy-lock` |

## 11. Limite cunoscute

- Distanța din RSSI Bluetooth este aproximativă și poate fi falsificată cu un atac de tip relay.
  Pentru deblocare sigură folosește și cheia FIDO2 sau parola.
- Fără root nu se pot citi regulile exacte ale firewall-ului, nici `sudoers`; pluginul raportează doar ce vede.
- `arch-audit` și `snapper` sunt opționale. Fără ele, rândurile respective sunt „indisponibile".
- Traducerile în franceză, maghiară, germană și spaniolă pentru sectoarele noi vin după cele în română și engleză
  (până atunci se afișează engleza).
