# CyberSec-MyWidgets

Acht **Desktop-Widgets für den Mac** („Meine Widgets“): Kalender, Wetter, die Lage des eigenen Netzes, die Infrastruktur, Internet und Geräte,
KI-Modelle und Morgenbriefings. Gebaut **ohne Xcode**, nur mit den Command Line Tools (`swiftc`), mit Daten aus dem eigenen Heimnetz.

Gegenstück zum [CyberSec-Lagebild](https://github.com/ConsultPro-IT/cybersec-lagebild) (Webseite und Dashboard, liefert die Daten) und zum
[Widget mit Fenster für die Angriffskarte](https://github.com/ConsultPro-IT/cybersec-lagebild-widget).

## So sieht es aus

Alle Bilder zeigen **erfundene Beispieldaten** (Ort „Beispielstadt“, ausgedachte Termine, Modelle und Meldungen); nichts stammt aus einem echten Netz.
Jedes Widget gibt es in vier Größen (klein, mittel, groß, extragroß; „Heute“ ab mittel), dunkel und hell nach Systemeinstellung.

| Heute | Kalender |
|---|---|
| ![Heute](docs/bilder/heute-gross.png) | ![Kalender](docs/bilder/kalender-gross.png) |
| **Wetter** | **Lage-Ampel** |
| ![Wetter](docs/bilder/wetter-gross.png) | ![Lage-Ampel](docs/bilder/lage-gross.png) |
| **Infrastruktur-Puls** | **Netz und Internet** |
| ![Infrastruktur-Puls](docs/bilder/puls-gross.png) | ![Netz und Internet](docs/bilder/netz-gross.png) |
| **KI-Werkstatt** | **Morgenbriefing** |
| ![KI-Werkstatt](docs/bilder/werkstatt-gross.png) | ![Morgenbriefing](docs/bilder/briefing-gross.png) |

Mittlere Größe und helles Schema:

![Heute mittel](docs/bilder/heute-mittel.png)
![Lage-Ampel mittel](docs/bilder/lage-mittel.png)
![Puls mittel, hell](docs/bilder/puls-mittel-hell.png)
![Wetter mittel](docs/bilder/wetter-mittel.png)

## Die Widgets

| Widget | Zeigt | Quelle |
|---|---|---|
| **Heute** | Datum, Wetter, nächste Termine | Open-Meteo, Kalender |
| **Kalender** | Termine heute und morgen, in groß der Monat mit Terminpunkten | EventKit (Kalender-App) |
| **Wetter** | aktuell, Stundenverlauf, Vorhersage, DWD-Warnungen | Open-Meteo, Brightsky |
| **Lage-Ampel** | Gesamtstufe, Zähler, die drei dringendsten Punkte | Board `:7076/api/lage` ([Format](docs/schnittstellen.md)) |
| **Infrastruktur-Puls** | Rechner erreichbar mit Antwortzeit, Prometheus-Alarme, GPU-Temperatur mit Abstand zur Drosselgrenze | Dashboard `:7070`, Prometheus `:9090` |
| **Netz und Internet** | Download, Upload, Ping mit Verlauf, Geräte online, unbekannte Geräte, WLAN | Speedtest `:7072`, Lagebild `:7073`, Dashboard |
| **KI-Werkstatt** | geladene Modelle mit Kontext, vLLM-Auslastung, letzte Messreihe | LM Studio, vLLM `:8000`, Messreihen-Ordner |
| **Morgenbriefing** | die Briefings vom Morgen als Kurztext | `:7071/briefings.json` ([Format](docs/schnittstellen.md)) |

Ein Klick öffnet je nach Widget die Kalender-, Wetter- oder LM-Studio-App, das Fenster der App „Meine Widgets“ (Briefings im vollen Text, Kalender-Freigabe) oder das
Fenster des CyberSec-Lagebild-Widgets.

## Voraussetzungen

- macOS 14 oder neuer, Apple Silicon, **Command Line Tools** (`xcode-select --install`). Xcode ist nicht nötig.
- Die Datenquellen aus der Tabelle. Welche Teile ein Widget braucht, steht in [`docs/schnittstellen.md`](docs/schnittstellen.md); fällt eine Teilquelle aus,
  zeigt das Widget den Rest und markiert die Lücke, bei vollständigem Ausfall den letzten gemerkten Stand mit „Offline“.
- Wetter und Kalender gehen ohne eigene Infrastruktur.

## Bauen und installieren

```sh
git clone https://github.com/ConsultPro-IT/cybersec-mywidgets.git && cd cybersec-mywidgets
cp konfiguration.beispiel konfiguration.local    # Adressen im Heimnetz, Standort, Kennungs-Präfix eintragen
./build.sh                                        # baut build/MeineWidgets.app, ad hoc signiert
./installieren.sh                                 # nach ~/Applications/Meine Widgets.app, meldet die Erweiterung an
./installieren.sh entfernen                       # rückgängig
```

Danach die App **„Meine Widgets“** einmal öffnen: den Zugriff auf den Kalender erlauben und „Lokales Netzwerk“ bestätigen (macOS fragt beim ersten Abruf).
Dann die Widgets über Rechtsklick auf den Schreibtisch → „Widgets bearbeiten …“ → „Meine Widgets“ hinzufügen. Der Reiter „Datenquellen“ der App prüft, welche Quellen antworten.

## iPhone und iPad

Dieselben acht Widgets laufen auch auf iPhone und iPad (iOS 17 oder neuer). Dafür braucht es **Xcode** und eine Apple-ID; die Mac-Widgets kommen weiter ohne Xcode aus.

```sh
./ios-bauen.sh simulator "iPhone 18 Pro"                  # Simulator, keine Signierung nötig
./ios-bauen.sh installieren-simulator "iPad Pro 11-inch (M5)"
./ios-bauen.sh installieren-geraet <UDID>                 # echtes Gerät bauen, installieren, starten; APPLE_TEAM_ID in konfiguration.local
```

Für ein echtes Gerät: Apple-ID in Xcode anmelden, am Gerät den Entwicklermodus einschalten (Einstellungen, Datenschutz & Sicherheit), das Gerät per Kabel verbinden
(`xcrun devicectl list devices` zeigt die UDID), nach der Installation dem Entwicklerprofil unter „VPN & Geräteverwaltung“ vertrauen.

`tools/xcodeprojekt.py` erzeugt `MeineWidgets.xcodeproj` aus denselben Quelldateien wie der Mac-Bau; die iOS-Hülle liegt in `iOS/`. Persönliche Werte (Kennung, Team)
stehen nicht im Projekt, sie kommen beim Bauen über Argumente. Unterschiede zum Mac: Die KI-Werkstatt zeigt nur den Spark (und LM Studio, wenn `LM_STUDIO_URL_MOBIL`
gesetzt ist, denn 127.0.0.1 ist dort nicht der Mac), die Messreihen gibt es nicht, Klicks auf Lage, System und Netz öffnen das Lagebild im Browser. Mit einer kostenlosen
Apple-ID laufen selbst gebaute Apps nur 7 Tage. Die Adressen im Heimnetz erreicht das Gerät nur im Heim-WLAN oder über ein VPN.

**Automatisch erneuern (kostenlose Apple-ID).** `tools/ios-erneuern.sh` signiert die App neu und installiert sie über das WLAN, bevor das Profil abläuft; Daten und Freigaben
der App bleiben erhalten. Xcode verwendet ein gültiges Profil weiter, ein bloßer Neubau verlängert also nichts: das Skript nimmt die Profile der App vorher aus dem Cache.
Die Geräte (UDIDs) stehen als `IOS_GERAETE` in `konfiguration.local`; das Gerät muss einmal per Kabel gekoppelt sein, der Entwicklermodus an, und Mac und Gerät im selben WLAN.

```sh
tools/ios-erneuern.sh status           # wie lange gilt das Profil noch, ist das Gerät erreichbar
tools/ios-erneuern.sh jetzt            # sofort erneuern
tools/ios-erneuern.sh zeitplan an      # Hintergrundauftrag: alle 30 Minuten prüfen, bei weniger als 3 Tagen Restlaufzeit erneuern
tools/ios-erneuern.sh zeitplan aus
```

Der Mac muss dafür an und angemeldet sein, die Apple-ID in Xcode angemeldet bleiben. Ist ein Gerät kurz vor Ablauf nicht erreichbar, erscheint eine Mitteilung.

## Vorschau ohne Bildschirmaufnahme

```sh
./vorschau.sh build/vorschau beispiel             # erfundene Beispieldaten, alle Größen, dunkel und hell, als PNG
./vorschau.sh build/live live wetter lage         # echte Daten (die Bilder zeigen dann Persönliches), nur diese Widgets
build/MeineWidgets.app/Contents/MacOS/MeineWidgets --selbsttest bild.png --reiter quellen   # Fenster der App als PNG
```

## Aufbau

- `Basis/` gemeinsamer Code: Farben (`Thema`), Bausteine, Abruf und Zwischenspeicher, `DatenProvider` (holt, merkt, zeigt bei Netzausfall den letzten Stand).
- `Widgets/` je Widget eine Datei (Daten, Quelle, Ansicht, Widget, Beispieldaten für die Vorschau); `MeineWidgets.swift` ist der Einstiegspunkt der Erweiterung.
- `App/` die Host-App: Kalender-Freigabe, Prüfung der Quellen, Briefing-Leser, Weitergabe von Klicks (`meine-widgets://kalender|wetter|werkstatt|kalender-zugriff|briefing`).
- `Vorschau/` Kommandozeilen-Vorschau und App-Icon (`tools/symbol.sh`).
- `konfiguration.local` (nicht im Repository) wird beim Bauen zu `build/Konfiguration.swift`; die Hosts, der Standort und die Pfade stehen also nicht im Quelltext.

## Wichtig vorab

- **Beispielumgebung im Code:** Die Widgets kennen feste Rechner-Rollen (`nas`, `spark`, `jetson`, `dbserver`, `vm`, `laptop`, `netz`) aus dem Dashboard des Schwesterprojekts und
  zwei Hosts (`NAS_HOST`, `SPARK_HOST`). Wer andere Rechner hat, passt die Kurznamen in `Widgets/InfrastrukturPuls.swift` und die Ports an.
- **Keine Anmeldung.** Die Widgets lesen unverschlüsselt (http) im lokalen Netz; macOS erlaubt das nur für lokale Adressen (`NSAllowsLocalNetworking`). Nicht für Quellen im Internet verwenden.
- **Nur lesen.** Die Widgets schicken ausschließlich `GET`-Anfragen und ändern nichts an den Rechnern.
- **Ad hoc signiert, ohne Entwickler-Konto.** Bei jedem neuen Bau ändert sich der Code-Hash; macOS kann die Kalender-Freigabe dann neu verlangen. Widgets sind Standbilder, das System
  taktet die Aktualisierung selbst (etwa alle 15 bis 20 Minuten).
- **Keine automatisierten Tests.** Geprüft wurde mit der Vorschau (alle Größen, dunkel und hell, Ausfall- und Grenzfälle) und im Betrieb.

## Stolpersteine beim Bauen ohne Xcode

- `@State`, `@Observable`, `#Preview` und AppIntents gehen mit den Command Line Tools nicht (die Makro-Plugins fehlen): hier `@StateObject` und nur `StaticConfiguration`.
- Die Erweiterung läuft immer in der Sandbox: Netz als Client, Kalender und lesender Zugriff auf den Messreihen-Ordner sind als Entitlements eingetragen (`build.sh`).
- Ob die Kalender-Freigabe der App auch für die Erweiterung gilt, zeigt das Protokoll: `log show --last 1h --predicate 'category == "kalender"'` (Messreihen: `category == "werkstatt"`).

## Lizenz

Code: [MIT](LICENSE). Das Wetter kommt von [Open-Meteo](https://open-meteo.com) (CC BY 4.0, nicht-kommerzielle Nutzung frei) und [Brightsky](https://brightsky.dev) (Warnungen des Deutschen Wetterdienstes);
bitte deren Nutzungsbedingungen beachten. Symbole: SF Symbols von Apple, nur im Rahmen der Apple-Lizenz auf Apple-Plattformen. Privates Projekt ohne Gewähr.
