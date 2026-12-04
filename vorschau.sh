#!/bin/zsh
# Baut die Kommandozeilen-Vorschau und rendert die Widget-Ansichten als PNG (ohne Xcode, ohne Bildschirmaufnahme).
# Aufruf: ./vorschau.sh [Ausgabeordner] [beispiel|live] [Widget …]
#   beispiel (Standard): erfundene Beispieldaten
#   live:                echte Daten aus dem Heimnetz; die Bilder zeigen dann Persönliches (Ordner build/vorschau ist nicht im Git)
#   Widget:              heute kalender wetter lage puls netz werkstatt briefing (ohne Angabe: alle)
set -e
cd "$(dirname "$0")"
source tools/konfiguration.sh
konfiguration_laden lose || exit 1
AUS=${1:-build/vorschau}
shift 2>/dev/null || true
swiftc -swift-version 5 -target arm64-apple-macos14.0 -parse-as-library -O ${=SWIFTFLAGS} \
  Basis/*.swift ${(f)"$(ls Widgets/*.swift | grep -v MeineWidgets.swift)"} Vorschau/Vorschau.swift build/Konfiguration.swift \
  -o build/vorschau-werkzeug
./build/vorschau-werkzeug "$AUS" "$@"
