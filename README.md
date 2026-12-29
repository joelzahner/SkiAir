# SkiAir 2.0

Minimalistische, native iOS-App zur **Ski-Analyse mit AirPods Pro 2 am Skischuh** — inklusive automatischer Abfahrts- und Kurvenerkennung, Schräglagen, G-Kräften, Links/Rechts-Symmetrie, Sprungerkennung, GPS/Barometer-Integration, Verlaufsdiagrammen und CSV-Export.

Gebaut und getestet in der Cloud über GitHub Actions — **kein MacBook** und **kein bezahltes Apple Developer Program** nötig.

## Download

- **Direktdownload:** [SkiAir.ipa herunterladen](https://github.com/joelzahner/SkiAir/releases/latest/download/SkiAir.ipa)
- **Release-Übersicht:** [Latest Release](https://github.com/joelzahner/SkiAir/releases/latest)
- **Build-Artefakt:** Tab **Actions** → letzter erfolgreicher Lauf (`SkiAir-ipa`)

---

## Was SkiAir 2.0 analysiert

### Live während der Fahrt (Tab «Fahrt»)
- **Halbkreis-Inklinometer:** Aktuelle Schräglage (`-70° … 0° … +70°`, Links/Rechts) mit dezenten Tages-Max-Markern
- **G-Kraft & Laufruhe:** Gesamt-G-Kraft (`g`, Schwerkraft + Bewegung) inkl. Tagesmaximum und Kantendämpfung/Chatter
- **Kurvenzähler:** Gesamt sowie aufgeteilt in `L` / `R` + letzte erkannte Kurve mit Winkel, G-Kraft & Carving-Score
- **Abfahrten & Lift:** Automatische Erkennung von `Abfahrt`, `Lift` und `Pause` (GPS/Barometer oder reiner IMU-Fallback)
- **Höhenmeter, Tempo & Sprünge:** Höhenmeter `↓`, aktuelles/maximales GPS-Tempo (`km/h`) und Sprünge (Airtime + Landungs-G)

### Auswertung & Verlauf (Tab «Analyse»)
- **Pro Skitag:** Anzahl Abfahrten, Fahrzeit vs. Liftzeit vs. Pause, Höhenmeter, Distanz, Max-/Ø-Schräglage, Max-/Ø-G-Kraft, Schlag-Peak, Umkantzeit, Laufruhe, Carving-Score (`0–100`) und Sprünge (inkl. max. Airtime)
- **Links vs. Rechts Symmetrie:** Direkter Vergleich von Kurvenanzahl, Ø- & Max-Schräglage und Ø-G-Kraft inkl. Symmetrie-Prozentwert
- **Diagramme (Swift Charts):** Abfahrten im Vergleich (Schräglage / G-Kraft / Kurven) sowie Zeitverlauf pro Abfahrt (Schräglage, G-Kraft, Höhe/Tempo)
- **Einzelkurven & Export:** Aufklappbare Liste jeder einzelnen Kurve (`#1…#N`) und nativer **CSV-Export** über den Teilen-Button (inkl. Excel/Numbers-kompatibler Tabellen)

### Live-Rohsensoren (Tab «Sensor»)
- Skischuh-Vorschau (kalibrierte Schräglage, Gesamt-G, Welt-Yaw-Rate) + alle klassischen CoreMotion-Werte (Ausrichtung, Beschleunigung, Drehrate, Schwerkraft, Quaternion, aktiver Ohrhörer).

---

## Wichtiges Setup am Skischuh

1. **Automatische Ohrerkennung ausschalten (sehr wichtig!)**  
   `Einstellungen → Bluetooth → [i] bei AirPods Pro → Automatische Ohrerkennung → Aus`  
   *Ohne diese Einstellung schaltet Apple die Bewegungssensoren aus, sobald der AirPod am Skischuh steckt.*
2. **Fest befestigen:** Einen AirPod (L oder R) rutschfest am Skischuh-Schaft oder Rist fixieren (Tape/Halterung/Klettband). Die Ausrichtung ist egal — durch die Kalibrierung funktioniert es sogar kopfüber oder schräg.
3. **2-Schritt-Kalibrierung:** In SkiAir auf **Skischuh kalibrieren** tippen:
   - *Schritt 1 (Neutral):* Skischuh flach und ruhig auf den Boden stellen und messen.
   - *Schritt 2 (Vorlage, optional aber empfohlen):* Skischuh ca. 20° nach vorne neigen und messen → trennt seitliche Schräglage (Carving) exakt von Vor-/Rücklage.
4. **Standort «Immer» (für die Jackentasche):** Damit GPS-Geschwindigkeit, Höhenmeter und die AirPods-Aufzeichnung auch bei gesperrtem iPhone weiterlaufen, `Ortungsdienste → SkiAir → Immer` erlauben. SkiAir nutzt zusätzlich einen unhörbaren 28-Hz-Hintergrund-Audio-Keepalive (`mixWithOthers`, unterbricht keine Musik), der beim Pausieren/Beenden sofort gestoppt wird.

---

## Update auf v2.0 (ohne Datenverlust)

Wenn du SkiAir v1 bereits über **Sideloadly** installiert hast:
1. Lade die neue `SkiAir.ipa` herunter.
2. Ziehe sie in Sideloadly, nutze **dieselbe Apple-ID** (Bundle ID bleibt `ch.joelzahner.skiair`) und klicke auf **Start**.
3. SkiAir wird direkt aktualisiert — zukünftige gespeicherte Skitage bleiben bei Updates erhalten.

> **Hinweis zu Erstinstallation (ohne MacBook):** Eine vollständige Schritt-für-Schritt-Anleitung für **Sideloadly** (Windows) und **SideStore** (direkt am iPhone nach 1× PC-Setup) findest du unter [sideloadly.io](https://sideloadly.io/) bzw. [docs.sidestore.io](https://docs.sidestore.io/). Kostenlose Apple-ID-Signaturen müssen alle **7 Tage** erneuert werden.

---

## Projektstruktur

```text
project.yml                              # XcodeGen-Spezifikation (v2.0.0, keine Paid-Entitlements)
.github/workflows/build-ipa.yml          # Automated Physics Tests + macOS Release IPA Build
Tests/
└── SkiAnalyticsSelfTest.swift           # Swift Unit-Tests (Kalibrierung, Kurven, Lift, Sprünge, CSV)
SkiAir/
├── Info.plist                           # CoreMotion, Location & Background Modes (location, audio)
├── SkiAirApp.swift                      # Einstiegspunkt mit SkiRecordingCoordinator
├── Assets.xcassets/                     # AccentColor & minimalistisches App-Icon
├── Models/
│   ├── HeadphoneSensorSnapshot.swift    # CoreMotion-Typen + Vector3-Mathematik
│   └── SkiModels.swift                  # Kalibrierung, Kurven, Sprünge, Abfahrten, Skitag & CSV
├── Services/
│   ├── HeadphoneMotionService.swift     # Thread-sichere CMHeadphoneMotionManager-Bridge
│   ├── SkiAnalyticsEngine.swift         # Reiner Foundation-Analyse-Engine (O(1) Streaming)
│   ├── LocationAltitudeService.swift    # CoreLocation GPS + CMAltimeter Barometer
│   ├── BackgroundAudioKeeper.swift      # Sub-hörbarer 28-Hz-Keepalive für gesperrtes Display
│   ├── SkiSessionStore.swift            # Atomares JSON, Draft-Recovery & CSV ShareLink
│   └── SkiRecordingCoordinator.swift    # Koordiniert Aufnahme, Kalibrierung & Lebenszyklus
└── Views/
    ├── MainTabView.swift                # 3 Tabs: Fahrt · Analyse · Sensor
    ├── SkiSessionView.swift             # Live-Cockpit mit Inklinometer & KPI-Raster
    ├── EdgeInclinometerView.swift       # Minimalistisches Halbkreis-Inklinometer
    ├── CalibrationSheetView.swift       # Geführte 2-Schritt-Skischuh-Kalibrierung
    ├── HistoryListView.swift            # Übersicht aller Skitage
    ├── SessionDetailView.swift          # Skitag-Analyse, Symmetrie, Charts & CSV-Export
    ├── RunDetailView.swift              # Detail-Auswertung & Verlauf pro Abfahrt
    ├── SensorMonitorView.swift          # Live-Rohsensoren + Skischuh-Vorschau
    ├── AttitudeReticleView.swift        # Minimalistisches Pitch/Roll/Yaw-Reticle
    └── SensorCardView.swift             # Karten- & Achsenzeilen-Komponenten
```
