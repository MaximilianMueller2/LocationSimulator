# Phase 1b: iPhone-Standort-Test

**Ziel:** Herausfinden, ob ein PC den Standort zuverlässig setzt, und was passiert, wenn die Verbindung
abreißt. Dauer: etwa 45 Minuten. Ein iPhone reicht, zum Beispiel deins.

**Voraussetzungen:** iOS 17.4 oder neuer, ein Kabel, das auch Daten überträgt, PC und iPhone im selben WLAN.

**Gut zu wissen**
- Während des Tests sehen **alle** Apps den falschen Standort, auch „Wo ist?“ und Navigation.
- Der Entwicklermodus senkt den Schutz des iPhones etwas. Nur mit eigenen PCs koppeln. Nach dem Test
  kannst du ihn in den Einstellungen wieder ausschalten.
- Bleibt der Standort einmal hängen: `zuruecksetzen` ausführen, sonst das iPhone neu starten.

## Schritt 1: PC vorbereiten

**Windows**
1. iTunes [direkt von Apple](https://www.apple.com/itunes/download/win64) installieren, **nicht** aus dem
   Microsoft Store. Danach den PC neu starten.
2. [Python 3.13](https://www.python.org/downloads/windows/) (64-Bit-Installer) installieren.
3. Das [Repo als ZIP](https://github.com/MaximilianMueller2/LocationSimulator/archive/refs/heads/claude/hopeful-cerf-7ujha5.zip)
   laden und entpacken. Im Ordner `spike\iphone` in die Adresszeile des Explorers `powershell` tippen, Enter.
4. Einrichten (dauert ein paar Minuten):

```powershell
py -3.13 -m venv venv
```

```powershell
.\venv\Scripts\python -m pip install -r requirements.txt
```

**Mac**
1. [Python 3.13](https://www.python.org/downloads/macos/) installieren.
2. Das ZIP von oben laden und entpacken. „Terminal“ öffnen, `cd ` tippen (mit Leerzeichen), den Ordner
   `spike/iphone` ins Fenster ziehen, Enter.
3. Einrichten:

```bash
python3.13 -m venv venv
```

```bash
./venv/bin/python -m pip install -r requirements.txt
```

Alle weiteren Befehle stehen für Windows da. **Auf dem Mac** statt `.\venv\Scripts\python` immer
`./venv/bin/python` schreiben. Admin-Rechte sind nicht vorgesehen. Verlangt etwas danach, bitte notieren.

## Schritt 2: iPhone vorbereiten

iPhone entsperren, Kabel einstecken, dann:

```powershell
.\venv\Scripts\python iphone_spike.py vorbereiten
```

Den Anweisungen folgen: „Vertrauen“ tippen, Entwicklermodus einschalten, Neustart, Befehl wiederholen.

**Erwartet:** `Alles bereit.`

## Schritt 3: Vier Durchläufe

Das Programm führt dich durch jeden Durchlauf, stellt Ja/Nein-Fragen und speichert das Ergebnis selbst.

| Durchlauf | Verbindung | WireGuard auf dem iPhone |
| --- | --- | --- |
| A | Kabel | aus |
| B | Kabel | **an** |
| C | WLAN | aus |
| D | WLAN | **an** |

A und B:

```powershell
.\venv\Scripts\python iphone_spike.py test --verbindung usb
```

C und D:

```powershell
.\venv\Scripts\python iphone_spike.py test --verbindung wlan
```

Für B und D muss Phase 1a auf diesem iPhone funktionieren. A und C gehen auch vorher.
Fragt Windows wegen der Firewall: **private** Netzwerke erlauben.

Ideal wäre A bis D auf einem Windows-PC und A und D zusätzlich auf dem Mac.

Falls der Standort danach nicht stimmt:

```powershell
.\venv\Scripts\python iphone_spike.py zuruecksetzen
```

## Schritt 4: Ergebnisse schicken

Im Ordner liegen Dateien wie `ergebnis-usb-vpn-aus-….md`. Den Inhalt bitte hier in den Chat kopieren.
Darin stehen keine Geräte-ID, kein Name und kein Standort von dir.

## Aufräumen

Den Ordner löschen. Im Benutzerordner liegt noch die kleine Datei `.grouplocation-spike-udid` mit der
Kennung des iPhones. Sie kann auch weg.
