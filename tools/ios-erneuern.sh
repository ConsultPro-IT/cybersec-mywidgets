#!/bin/zsh
# Erneuert „Meine Widgets“ auf iPhone und iPad, bevor das Profil abläuft (kostenlose Apple-ID: 7 Tage).
#
#   tools/ios-erneuern.sh                    prüft alle Geräte aus IOS_GERAETE, erneuert was in weniger als 3 Tagen abläuft
#   tools/ios-erneuern.sh jetzt              erneuert alle Geräte sofort
#   tools/ios-erneuern.sh status             zeigt je Gerät, wie lange das Profil noch gilt
#   tools/ios-erneuern.sh zeitplan an|aus    legt den Hintergrundauftrag (alle 30 Minuten) an oder entfernt ihn
#
# Voraussetzungen: Gerät einmal per Kabel gekoppelt, Entwicklermodus an, Gerät und Mac im selben WLAN,
# Apple-ID in Xcode angemeldet, APPLE_TEAM_ID und IOS_GERAETE (UDIDs, durch Leerzeichen getrennt) in konfiguration.local.
#
# Warum der Umweg über den Cache: Xcode nimmt ein vorhandenes Profil wieder, solange es gültig ist. Ein bloßer Neubau
# verlängert also nichts. Das Skript nimmt die Profile dieser App vorher aus dem Cache, Xcode holt dann ein frisches
# (wieder 7 Tage) und das Skript installiert die App über das Netz. Daten und Freigaben der App bleiben erhalten.

PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")/.." || exit 1
source tools/konfiguration.sh
konfiguration_laden streng || exit 1

SCHWELLE=$((3 * 24 * 3600))          # erneuern, wenn das Profil in weniger als 3 Tagen abläuft
WARNUNG=$((24 * 3600))               # Mitteilung, wenn es in weniger als einem Tag abläuft und das Gerät nicht erreichbar ist
ZUSTAND=build/ios-erneuerung
APP=build/ios/Build/Products/Debug-iphoneos/MeineWidgets.app
PROFILE="$HOME/Library/Developer/Xcode/UserData/Provisioning Profiles"
mkdir -p "$ZUSTAND"

protokoll() { print -r -- "$(date '+%F %T') $*"; }
meldung() { osascript -e "display notification \"$1\" with title \"Meine Widgets\"" >/dev/null 2>&1; }
name_von() { xcrun devicectl list devices 2>/dev/null | grep -F "$1" | sed -E 's/ {2,}.*//' | head -1; }
erreichbar() { xcrun devicectl list devices 2>/dev/null | grep -F "$1" | grep -Eq '(^|[[:space:]])(connected|available)'; }
unix_zeit() { date -j -u -f '%Y-%m-%dT%H:%M:%SZ' "$1" +%s 2>/dev/null; }

# Ablauf der Profile in einer .app als Unix-Zeit: der frühere von App und Erweiterung
ablauf_von() {
  local f t kleinste=0 tmp; tmp=$(mktemp)
  for f in "$1/embedded.mobileprovision" "$1"/PlugIns/*.appex/embedded.mobileprovision(N); do
    [[ -f $f ]] || continue
    security cms -D -i "$f" > "$tmp" 2>/dev/null || continue
    t=$(plutil -extract ExpirationDate raw -o - "$tmp" 2>/dev/null) || continue
    t=$(unix_zeit "$t") || continue
    (( kleinste == 0 || t < kleinste )) && kleinste=$t
  done
  rm -f "$tmp"
  print $kleinste
}

# Profile dieser App aus dem Xcode-Cache nehmen, damit Xcode neue holt
profile_entfernen() {
  local f name tmp; tmp=$(mktemp)
  for f in "$PROFILE"/*.mobileprovision(N); do
    security cms -D -i "$f" > "$tmp" 2>/dev/null || continue
    name=$(plutil -extract Name raw -o - "$tmp" 2>/dev/null)
    case $name in
      *": ${KENNUNG_PRAEFIX}.meinewidgets.ios"|*": ${KENNUNG_PRAEFIX}.meinewidgets.ios.widget")
        rm -f "$f"; protokoll "Profil aus dem Cache genommen: $name" ;;
    esac
  done
  rm -f "$tmp"
}

verbleibend() {   # Sekunden bis zum Ablauf für Gerät $1; ist nichts gemerkt, 0
  local a=0; [[ -f $ZUSTAND/$1.ablauf ]] && a=$(<"$ZUSTAND/$1.ablauf")
  print $(( a > 0 ? a - $(date +%s) : 0 ))
}

zeitplan() {
  local label="${KENNUNG_PRAEFIX}.meinewidgets.erneuern"
  local plist="$HOME/Library/LaunchAgents/$label.plist" ziel="gui/$(id -u)"
  case $1 in
    an)
      mkdir -p "$HOME/Library/LaunchAgents" "$HOME/Library/Logs"
      cat > "$plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$label</string>
  <key>ProgramArguments</key><array><string>/bin/zsh</string><string>$PWD/tools/ios-erneuern.sh</string></array>
  <key>WorkingDirectory</key><string>$PWD</string>
  <key>StartInterval</key><integer>1800</integer>
  <key>RunAtLoad</key><true/>
  <key>ProcessType</key><string>Background</string>
  <key>StandardOutPath</key><string>$HOME/Library/Logs/meine-widgets-erneuern.log</string>
  <key>StandardErrorPath</key><string>$HOME/Library/Logs/meine-widgets-erneuern.log</string>
</dict></plist>
PLIST
      launchctl bootout "$ziel/$label" 2>/dev/null
      launchctl bootstrap "$ziel" "$plist" && print "Zeitplan an: alle 30 Minuten, Protokoll in ~/Library/Logs/meine-widgets-erneuern.log" ;;
    aus)
      launchctl bootout "$ziel/$label" 2>/dev/null; rm -f "$plist"; print "Zeitplan aus." ;;
    *) print "tools/ios-erneuern.sh zeitplan an|aus"; exit 1 ;;
  esac
}

modus=${1:-pruefen}
[[ $modus == zeitplan ]] && { zeitplan "${2:-}"; exit $?; }

geraete=(${=IOS_GERAETE:-})
(( ${#geraete} )) || { print -u2 "IOS_GERAETE fehlt in konfiguration.local (UDIDs aus: xcrun devicectl list devices)"; exit 1; }
[[ -n ${APPLE_TEAM_ID:-} ]] || { print -u2 "APPLE_TEAM_ID fehlt in konfiguration.local"; exit 1; }

if [[ $modus == status ]]; then
  for g in $geraete; do
    rest=$(verbleibend $g)
    if (( rest > 0 )); then
      printf '%s: Profil gilt noch %d Tage %d Stunden (bis %s)\n' "$(name_von $g)" $((rest / 86400)) $((rest % 86400 / 3600)) "$(date -r $(<"$ZUSTAND/$g.ablauf") '+%d.%m. %H:%M')"
    else
      printf '%s: Ablauf unbekannt oder abgelaufen, wird beim nächsten Lauf erneuert\n' "$(name_von $g)"
    fi
    erreichbar $g && print "  erreichbar" || print "  nicht erreichbar"
  done
  exit 0
fi

# nur ein Lauf gleichzeitig; eine alte Sperre (älter als 30 Minuten) gilt als verwaist
[[ -n $(find "$ZUSTAND/lauf.sperre" -maxdepth 0 -mmin +30 2>/dev/null) ]] && rmdir "$ZUSTAND/lauf.sperre" 2>/dev/null
mkdir "$ZUSTAND/lauf.sperre" 2>/dev/null || exit 0
trap 'rmdir "$ZUSTAND/lauf.sperre" 2>/dev/null' EXIT

faellig=()
for g in $geraete; do
  if [[ $modus == jetzt ]] || (( $(verbleibend $g) < SCHWELLE )); then faellig+=($g); fi
done
(( ${#faellig} )) || exit 0

bereit=()
for g in $faellig; do
  if erreichbar $g; then
    bereit+=($g)
  else
    rest=$(verbleibend $g)
    protokoll "$(name_von $g) nicht erreichbar"
    # nur warnen, wenn der Ablauf bekannt ist und näher als ein Tag, höchstens alle 6 Stunden
    if (( rest > 0 && rest < WARNUNG )); then
      letzte=0; [[ -f $ZUSTAND/$g.warnung ]] && letzte=$(<"$ZUSTAND/$g.warnung")
      if (( $(date +%s) - letzte > 6 * 3600 )); then
        meldung "$(name_von $g) ist nicht erreichbar, das Profil läuft in weniger als einem Tag ab. Gerät entsperren, ins WLAN bringen oder per Kabel anschließen."
        date +%s > "$ZUSTAND/$g.warnung"
      fi
    fi
  fi
done
(( ${#bereit} )) || exit 0

protokoll "Erneuerung für ${#bereit} Gerät(e): $(for g in $bereit; do name_von $g; done | paste -sd, -)"
profile_entfernen
if ! xcodebuild -project MeineWidgets.xcodeproj -scheme MeineWidgets -derivedDataPath build/ios "MW_KENNUNG=$KENNUNG_PRAEFIX" \
     -sdk iphoneos -destination 'generic/platform=iOS' -allowProvisioningUpdates "DEVELOPMENT_TEAM=$APPLE_TEAM_ID" build \
     > "$ZUSTAND/xcodebuild.log" 2>&1; then
  protokoll "Bau fehlgeschlagen, letzte Zeilen von $ZUSTAND/xcodebuild.log:"; tail -15 "$ZUSTAND/xcodebuild.log"
  meldung "Erneuern fehlgeschlagen (Bau). Protokoll: ~/Library/Logs/meine-widgets-erneuern.log"
  exit 1
fi

neu=$(ablauf_von "$APP")
(( neu > $(date +%s) )) || { protokoll "Das neue Profil ist ungültig oder nicht lesbar"; meldung "Erneuern fehlgeschlagen (Profil)."; exit 1; }

fehler=0
for g in $bereit; do
  if xcrun devicectl device install app --device $g "$APP" > "$ZUSTAND/installieren-$g.log" 2>&1; then
    print $neu > "$ZUSTAND/$g.ablauf"; rm -f "$ZUSTAND/$g.warnung"
    protokoll "$(name_von $g) erneuert, Profil gilt bis $(date -r $neu '+%F %H:%M')"
    meldung "$(name_von $g): Widgets erneuert, gültig bis $(date -r $neu '+%d.%m.')."
  else
    fehler=1
    protokoll "Installation auf $(name_von $g) fehlgeschlagen:"; tail -8 "$ZUSTAND/installieren-$g.log"
    meldung "Installation auf $(name_von $g) fehlgeschlagen. Protokoll: ~/Library/Logs/meine-widgets-erneuern.log"
  fi
done
exit $fehler
