# Wird von build.sh, installieren.sh und vorschau.sh eingelesen (source), nicht direkt ausgeführt.
# Aufrufen im Projektordner (cd vorher):  konfiguration_laden streng   oder   konfiguration_laden lose
#
# Liest konfiguration.local. Fehlt sie, bricht "streng" ab (Bauen, Installieren), "lose" nimmt konfiguration.beispiel
# (Vorschau mit Beispieldaten braucht keine echten Adressen). Prüft die Werte, setzt die Variablen für die Skripte und
# schreibt build/Konfiguration.swift, das in Widget, App und Vorschau einkompiliert wird.

konfiguration_laden() {
  local modus=${1:-lose}
  if [[ -f konfiguration.local ]]; then
    source konfiguration.local
  elif [[ "$modus" == streng ]]; then
    print -u2 "konfiguration.local fehlt. Anlegen mit:  cp konfiguration.beispiel konfiguration.local  und dann die Werte eintragen."
    return 1
  else
    source konfiguration.beispiel
  fi

  local rechner='^[A-Za-z0-9.-]+$'
  [[ "$NAS_HOST" =~ $rechner ]] || { print -u2 "NAS_HOST: nur Buchstaben, Ziffern, Punkte, Bindestriche (jetzt: '$NAS_HOST')."; return 1; }
  [[ "$SPARK_HOST" =~ $rechner ]] || { print -u2 "SPARK_HOST: nur Buchstaben, Ziffern, Punkte, Bindestriche (jetzt: '$SPARK_HOST')."; return 1; }

  LM_STUDIO_URL=${LM_STUDIO_URL%/}
  if [[ "$LM_STUDIO_URL" != http://?* && "$LM_STUDIO_URL" != https://?* ]] || [[ "$LM_STUDIO_URL" == *[\"\\\ ]* ]]; then
    print -u2 "LM_STUDIO_URL muss eine http- oder https-Adresse ohne Leerzeichen und Anführungszeichen sein (jetzt: '$LM_STUDIO_URL')."
    return 1
  fi
  if [[ -z "$KENNUNG_PRAEFIX" || "$KENNUNG_PRAEFIX" == *[^A-Za-z0-9.-]* ]]; then
    print -u2 "KENNUNG_PRAEFIX darf nur Buchstaben, Ziffern, Punkte und Bindestriche enthalten (jetzt: '$KENNUNG_PRAEFIX')."
    return 1
  fi
  local zahl='^-?[0-9]+(\.[0-9]+)?$'
  [[ "$WETTER_BREITE" =~ $zahl && "$WETTER_LAENGE" =~ $zahl ]] || { print -u2 "WETTER_BREITE und WETTER_LAENGE müssen Dezimalzahlen sein."; return 1; }
  [[ "$WETTER_ORT" == *[\"\\]* || -z "$WETTER_ORT" ]] && { print -u2 "WETTER_ORT darf nicht leer sein und keine Anführungszeichen oder Rückwärtsschrägstriche enthalten."; return 1; }
  if [[ "$MESSREIHEN_ORDNER" != "$HOME"/?* || "$MESSREIHEN_ORDNER" == *[\"\\\<\>\&]* ]]; then
    print -u2 "MESSREIHEN_ORDNER muss ein Pfad unter $HOME sein (jetzt: '$MESSREIHEN_ORDNER')."
    return 1
  fi
  if [[ "$LM_STUDIO_APP" == *[\"\\]* ]]; then print -u2 "LM_STUDIO_APP darf keine Anführungszeichen oder Rückwärtsschrägstriche enthalten."; return 1; fi
  LM_STUDIO_APP=${LM_STUDIO_APP:-/Applications/LM Studio.app}
  KALENDER_AUSSCHLUSS=${KALENDER_AUSSCHLUSS:-}
  LM_STUDIO_URL_MOBIL=${LM_STUDIO_URL_MOBIL:-}
  LM_STUDIO_URL_MOBIL=${LM_STUDIO_URL_MOBIL%/}
  if [[ -n "$LM_STUDIO_URL_MOBIL" ]] && { [[ "$LM_STUDIO_URL_MOBIL" != http://?* && "$LM_STUDIO_URL_MOBIL" != https://?* ]] || [[ "$LM_STUDIO_URL_MOBIL" == *[\"\\\ ]* ]]; }; then
    print -u2 "LM_STUDIO_URL_MOBIL muss leer oder eine http-/https-Adresse ohne Leerzeichen und Anführungszeichen sein."; return 1
  fi
  if [[ "$KALENDER_AUSSCHLUSS" == *[\"\\]* ]]; then print -u2 "KALENDER_AUSSCHLUSS darf keine Anführungszeichen oder Rückwärtsschrägstriche enthalten."; return 1; fi
  MESSREIHEN_ORDNER=${MESSREIHEN_ORDNER%/}
  # Für die Ausnahme in der Sandbox: Pfad relativ zum Home-Ordner, mit abschließendem Schrägstrich
  MESSREIHEN_REL="${MESSREIHEN_ORDNER#$HOME}/"

  mkdir -p build
  cat > build/Konfiguration.swift <<SW
import Foundation

// Erzeugt von tools/konfiguration.sh aus konfiguration.local. Nicht von Hand ändern, nicht einchecken.
enum Konfiguration {
    /// Kennung der App (die Erweiterung hängt ".widget" an)
    static let kennung = "$KENNUNG_PRAEFIX.meinewidgets"
    static let nasHost = "$NAS_HOST"
    static let sparkHost = "$SPARK_HOST"
    static let lmStudio = URL(string: "$LM_STUDIO_URL")!
    /// Adresse von LM Studio für iPhone und iPad (dort ist 127.0.0.1 nicht der Mac); leer = Mac-Teil der KI-Werkstatt entfällt
    static let lmStudioMobil: URL? = "$LM_STUDIO_URL_MOBIL".isEmpty ? nil : URL(string: "$LM_STUDIO_URL_MOBIL")
    /// Pfad der LM-Studio-App (Ziel des Klicks auf das Widget „KI-Werkstatt“)
    static let lmStudioApp = "$LM_STUDIO_APP"
    /// Kalender, die Kalender- und Heute-Widget nicht anzeigen: „Name“, „Quelle/Name“, „typ:abo“ oder „typ:geburtstag“
    static let kalenderAusschluss: [String] = "$KALENDER_AUSSCHLUSS".split(separator: "|")
        .map { \$0.trimmingCharacters(in: .whitespaces) }.filter { !\$0.isEmpty }
    static let ortName = "$WETTER_ORT"
    static let ortBreite = $WETTER_BREITE
    static let ortLaenge = $WETTER_LAENGE
    /// Ordner der Messreihen des Harness (lesender Zugriff über eine Ausnahme der Sandbox)
    static let messreihenOrdner = "$MESSREIHEN_ORDNER"

    /// Adresse eines Dienstes auf dem NAS, zum Beispiel nas(7076, "/api/lage")
    static func nas(_ port: Int, _ pfad: String) -> URL { URL(string: "http://\(nasHost):\(port)\(pfad)")! }
    /// Adresse eines Dienstes auf dem Spark
    static func spark(_ port: Int, _ pfad: String) -> URL { URL(string: "http://\(sparkHost):\(port)\(pfad)")! }
}
SW
}
