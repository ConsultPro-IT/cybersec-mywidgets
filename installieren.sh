#!/bin/zsh
# Kopiert die App als „Meine Widgets.app“ nach ~/Applications und meldet die Widget-Erweiterung beim System an.
# Die Bundle-Kennungen kommen aus konfiguration.local (KENNUNG_PRAEFIX). Bleiben sie unverändert, bleiben schon
# platzierte Widgets auf dem Schreibtisch erhalten.
# Rückgängig: ./installieren.sh entfernen
set -e
cd "$(dirname "$0")"
source tools/konfiguration.sh
konfiguration_laden streng || exit 1

ZIEL="$HOME/Applications/Meine Widgets.app"
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister

abmelden() {
  local app="$1"
  [[ -d "$app" ]] || return 0
  pluginkit -r "$app/Contents/PlugIns/MeineWidgets-Widget.appex" 2>/dev/null || true
  $LSREG -u "$app" 2>/dev/null || true
  rm -rf "$app"
  echo "Entfernt: $app"
}

if [[ "${1:-}" == "entfernen" ]]; then
  abmelden "$ZIEL"
  exit 0
fi

[[ -d build/MeineWidgets.app ]] || { echo "Erst ./build.sh ausführen"; exit 1; }
mkdir -p "$HOME/Applications"
abmelden "$ZIEL"
cp -R build/MeineWidgets.app "$ZIEL"
$LSREG -f "$ZIEL"
pluginkit -a "$ZIEL/Contents/PlugIns/MeineWidgets-Widget.appex"
echo "Installiert: $ZIEL"
pluginkit -m -v -i "$KENNUNG_PRAEFIX.meinewidgets.widget" || true
