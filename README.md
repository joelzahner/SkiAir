# SkiAir

Minimalistische, native iOS-App zum Auslesen und Anzeigen der Live-Sensordaten von **AirPods Pro 2** — gebaut in der Cloud über GitHub Actions, damit du **kein MacBook** und **kein bezahltes Apple Developer Program** brauchst.

## Download

Die aktuellste unsignierte `.ipa`-Datei wird bei jedem Push auf `main` automatisch gebaut und veröffentlicht:

- **Direktdownload:** [SkiAir.ipa herunterladen](https://github.com/joelzahner/SkiAir/releases/latest/download/SkiAir.ipa)
- **Release-Übersicht:** [Latest Release](https://github.com/joelzahner/SkiAir/releases/latest)
- **Build-Artefakt:** Im Tab **Actions** unter dem jeweils letzten erfolgreichen Lauf (`SkiAir-ipa`).

---

## Welche Sensordaten werden angezeigt?

Über Apples offizielle **CoreMotion**-API (`CMHeadphoneMotionManager`, sowie ab iOS 18 zusätzlich `CMHeadphoneActivityManager`) liest SkiAir alle freigegebenen Bewegungsdaten der AirPods Pro 2 live aus:

- **Ausrichtung (Attitude):** Pitch (Nicken), Roll (Neigen), Yaw (Drehen) in `°` inkl. minimalistischem Reticle und Nullpunkt-Kalibrierung
- **Beschleunigung (User Acceleration):** X-, Y-, Z-Achse in `g` sowie Gesamtbetrag `|a|` in `g` und `m/s²` (ohne Schwerkraft)
- **Drehrate (Gyroskop):** X-, Y-, Z-Achse in `°/s` (Standard) oder `rad/s`
- **Schwerkraft (Gravity):** X-, Y-, Z-Achse in `g`
- **Details (einklappbar):** Quaternion (`x, y, z, w`), aktiver Ohrhörer (`Links` / `Rechts` / `Standard`), Aktivität (ab iOS 18: Ruhig / Gehen / Laufen / Bewegung), Messwerte-Zähler und Zeitstempel

> **Hinweis zu Apples API-Grenzen:** Apple gibt für Drittanbieter-Apps nur die fusionierten IMU-Bewegungsdaten frei (`~25 Hz`). Kein Zugriff besteht auf Rohdaten einzelner Ohrhörer gleichzeitig, Hauterkennungs-/Roh-Optiksensoren, Ladestand pro Bud, Mikrofon-Spektrum oder Hörtest-Sensoren.

---

## Kostenlos auf dem iPhone installieren (ohne MacBook)

Eine unsignierte `.ipa` muss vor dem Start mit deiner kostenlosen Apple-ID signiert werden. Dafür stehen folgende bewährte Gratis-Wege offen:

### Variante 1: SideStore (empfohlen — nach 1× Einrichtung direkt am iPhone)

1. Einmalig über einen **Windows- oder Linux-PC** SideStore auf dem iPhone einrichten (offizielle Anleitung: [docs.sidestore.io](https://docs.sidestore.io/)) und **LocalDevVPN** aus dem App Store installieren.
2. Auf dem iPhone den **Entwicklermodus** aktivieren: `Einstellungen → Datenschutz & Sicherheit → Entwicklermodus → Ein` (Neustart bestätigen).
3. [SkiAir.ipa](https://github.com/joelzahner/SkiAir/releases/latest/download/SkiAir.ipa) auf dem iPhone herunterladen.
4. **SideStore** öffnen → unter `My Apps` auf `+` tippen → `SkiAir.ipa` auswählen → installieren.
5. Alle **7 Tage** genügt ein Tipp auf *Refresh All* in SideStore (mit aktivem LocalDevVPN) — ganz ohne PC.

### Variante 2: Sideloadly (Windows-PC)

1. [Sideloadly](https://sideloadly.io/) sowie Apple **iTunes** und **iCloud** (jeweils die direkte Apple-Installer-Version, nicht aus dem Microsoft Store) unter Windows installieren.
2. iPhone per USB-Kabel verbinden und auf dem iPhone *Diesem Computer vertrauen* tippen.
3. [SkiAir.ipa](https://github.com/joelzahner/SkiAir/releases/latest/download/SkiAir.ipa) herunterladen und in das Sideloadly-Fenster ziehen.
4. Eigene (kostenlose) Apple-ID eingeben und auf **Start** klicken.
5. Auf dem iPhone unter `Einstellungen → Allgemein → VPN & Geräteverwaltung → Entwickler-App` der eigenen Apple-ID vertrauen.
6. Entwicklermodus aktivieren (falls noch nicht geschehen) und **SkiAir** öffnen.

### Variante 3: AltStore Classic (Windows-PC)

1. AltServer unter Windows installieren ([altstore.io](https://altstore.io/)) und AltStore auf das iPhone laden.
2. `SkiAir.ipa` auf dem iPhone speichern, in AltStore unter `My Apps → +` auswählen und signieren.
3. Im selben WLAN erneuert AltStore die 7-Tage-Signatur automatisch.

---

## Wichtige Einschränkungen bei kostenloser Apple-ID

- **7-Tage-Ablauf:** Kostenlose Apple-ID-Signaturen sind 7 Tage gültig und müssen danach erneuert werden (SideStore macht das direkt am iPhone, AltStore/Sideloadly über WLAN am PC).
- **App-Limit:** Maximal 3 per Sideload installierte Apps gleichzeitig aktiv.
- **Berechtigungen:** Beim ersten Start nach *«Bewegung & Fitness»* fragen — bitte erlauben, damit die AirPods-Daten ausgelesen werden dürfen.
- **Voraussetzungen:** iPhone mit **iOS 16 oder neuer** (Aktivitätsanzeige & passive Verbindungserkennung ab iOS 18) und AirPods Pro 2 (oder andere AirPods mit 3D-Audio/Head-Tracking).

---

## Projektstruktur

```text
project.yml                              # XcodeGen-Spezifikation (keine Paid-Entitlements)
.github/workflows/build-ipa.yml          # macOS CI-Pipeline für unsignierte SkiAir.ipa
SkiAir/
├── Info.plist                           # NSMotionUsageDescription & Launch Screen
├── SkiAirApp.swift                      # SwiftUI Einstiegspunkt
├── Assets.xcassets/                     # AccentColor & minimalistisches App-Icon
├── Models/
│   └── HeadphoneSensorSnapshot.swift    # Sendable Datenmodelle & Status-Typen
├── Services/
│   └── HeadphoneMotionService.swift     # CoreMotion-Bridge, Kalibrierung & Audio-Route
└── Views/
    ├── AttitudeReticleView.swift        # Minimalistisches Pitch/Roll/Yaw-Reticle
    ├── SensorCardView.swift             # Karten- & Achsenzeilen-Komponenten
    └── ContentView.swift                # Hauptansicht (Light & Dark Mode)
```
