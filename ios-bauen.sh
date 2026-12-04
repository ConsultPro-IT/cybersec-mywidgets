#!/bin/zsh
# Baut die App „Meine Widgets“ für iPhone und iPad (mit Widget-Erweiterung) mit Xcode.
# Aufruf:
#   ./ios-bauen.sh simulator [Gerätename]    Simulator, keine Signierung nötig   (Standard: iPhone 18 Pro)
#   ./ios-bauen.sh geraet <UDID>             echtes Gerät, automatische Signierung mit der Apple-ID aus Xcode
#                                            (APPLE_TEAM_ID in konfiguration.local)
#   ./ios-bauen.sh installieren-simulator [Gerätename]   baut und installiert im Simulator
set -e
cd "$(dirname "$0")"
source tools/konfiguration.sh
konfiguration_laden streng || exit 1
python3 -I tools/xcodeprojekt.py

PROJ=(-project MeineWidgets.xcodeproj -scheme MeineWidgets -derivedDataPath build/ios "MW_KENNUNG=$KENNUNG_PRAEFIX")
modus=${1:-simulator}
case "$modus" in
  simulator|installieren-simulator)
    geraet=${2:-iPhone 18 Pro}
    xcodebuild "${PROJ[@]}" -sdk iphonesimulator -destination "platform=iOS Simulator,name=$geraet" build 2>&1 | tail -25
    if [[ "$modus" == installieren-simulator ]]; then
      xcrun simctl boot "$geraet" 2>/dev/null || true
      xcrun simctl install "$geraet" build/ios/Build/Products/Debug-iphonesimulator/MeineWidgets.app
      echo "Installiert im Simulator: $geraet"
    fi
    ;;
  geraet)
    [[ -n "$2" ]] || { echo "UDID des Geräts fehlt (xcrun devicectl list devices)"; exit 1; }
    [[ -n "$APPLE_TEAM_ID" ]] || { echo "APPLE_TEAM_ID fehlt in konfiguration.local"; exit 1; }
    xcodebuild "${PROJ[@]}" -sdk iphoneos -destination "id=$2" -allowProvisioningUpdates "DEVELOPMENT_TEAM=$APPLE_TEAM_ID" build 2>&1 | tail -25
    ;;
  installieren-geraet)
    # baut, installiert und startet die App auf dem Gerät (Entwicklermodus muss am Gerät an sein)
    [[ -n "$2" ]] || { echo "UDID des Geräts fehlt (xcrun devicectl list devices)"; exit 1; }
    [[ -n "$APPLE_TEAM_ID" ]] || { echo "APPLE_TEAM_ID fehlt in konfiguration.local"; exit 1; }
    xcodebuild "${PROJ[@]}" -sdk iphoneos -destination "id=$2" -allowProvisioningUpdates "DEVELOPMENT_TEAM=$APPLE_TEAM_ID" build 2>&1 | tail -25
    app=build/ios/Build/Products/Debug-iphoneos/MeineWidgets.app
    xcrun devicectl device install app --device "$2" "$app"
    kennung=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
    xcrun devicectl device process launch --device "$2" "$kennung"
    ;;
  *) echo "Unbekannter Modus: $modus"; exit 1 ;;
esac
