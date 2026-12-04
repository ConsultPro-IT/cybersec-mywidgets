#!/bin/zsh
# Baut MeineWidgets.app (Host-App plus Widget-Erweiterung mit allen Widgets) nur mit den Command Line Tools, ohne Xcode.
# Signiert ad hoc (ohne Entwickleridentität). Aufruf: ./build.sh
# Vorher einmal konfiguration.beispiel nach konfiguration.local kopieren und anpassen.
set -e
cd "$(dirname "$0")"
source tools/konfiguration.sh
konfiguration_laden streng || exit 1

NAME=MeineWidgets
APP=build/$NAME.app
EXT=$APP/Contents/PlugIns/$NAME-Widget.appex
ZIEL=arm64-apple-macos14.0
VERSION=1

rm -rf $APP && mkdir -p $APP/Contents/MacOS $APP/Contents/Resources $EXT/Contents/MacOS
[[ -f App/AppIcon.icns ]] && cp App/AppIcon.icns $APP/Contents/Resources/AppIcon.icns

# Widget-Erweiterung: Basis, alle Widgets samt Einstiegspunkt
swiftc -swift-version 5 -target $ZIEL -parse-as-library -application-extension -O \
  -Xlinker -e -Xlinker _NSExtensionMain \
  Basis/*.swift Widgets/*.swift build/Konfiguration.swift \
  -o $EXT/Contents/MacOS/$NAME-Widget

# Host-App: Basis, die Widget-Ansichten (ohne den Einstiegspunkt der Erweiterung) und das Fenster
swiftc -swift-version 5 -target $ZIEL -parse-as-library -O \
  Basis/*.swift ${(f)"$(ls Widgets/*.swift | grep -v MeineWidgets.swift)"} App/*.swift build/Konfiguration.swift \
  -o $APP/Contents/MacOS/$NAME

cat > $EXT/Contents/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$KENNUNG_PRAEFIX.meinewidgets.widget</string>
<key>CFBundleExecutable</key><string>$NAME-Widget</string>
<key>CFBundleName</key><string>Meine Widgets</string>
<key>CFBundleDisplayName</key><string>Meine Widgets</string>
<key>CFBundlePackageType</key><string>XPC!</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>NSLocalNetworkUsageDescription</key><string>Die Widgets holen Lage, Messwerte und Briefings aus dem lokalen Netz.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Das Kalender-Widget zeigt Ihre nächsten Termine.</string>
<key>NSCalendarsUsageDescription</key><string>Das Kalender-Widget zeigt Ihre nächsten Termine.</string>
<key>NSExtension</key><dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>
</dict></plist>
PL

cat > $APP/Contents/Info.plist <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$KENNUNG_PRAEFIX.meinewidgets</string>
<key>CFBundleExecutable</key><string>$NAME</string>
<key>CFBundleName</key><string>Meine Widgets</string>
<key>CFBundleDisplayName</key><string>Meine Widgets</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>$VERSION</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleURLTypes</key><array><dict>
<key>CFBundleURLName</key><string>$KENNUNG_PRAEFIX.meinewidgets</string>
<key>CFBundleURLSchemes</key><array><string>meine-widgets</string></array>
</dict></array>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>NSLocalNetworkUsageDescription</key><string>Meine Widgets prüft die Datenquellen im lokalen Netz.</string>
<key>NSCalendarsFullAccessUsageDescription</key><string>Meine Widgets braucht den Kalender, damit das Kalender-Widget Ihre Termine zeigen kann.</string>
<key>NSCalendarsUsageDescription</key><string>Meine Widgets braucht den Kalender, damit das Kalender-Widget Ihre Termine zeigen kann.</string>
</dict></plist>
PL

# Sandbox der Erweiterung (Widgets laufen immer darin): Netz als Client, Kalender, lesender Zugriff auf den Messreihen-Ordner
cat > build/ext.entitlements <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>com.apple.security.app-sandbox</key><true/>
<key>com.apple.security.network.client</key><true/>
<key>com.apple.security.personal-information.calendars</key><true/>
<key>com.apple.security.temporary-exception.files.home-relative-path.read-only</key>
<array><string>$MESSREIHEN_REL</string></array>
</dict></plist>
PL

codesign --force -s - --entitlements build/ext.entitlements $EXT
codesign --force -s - $APP
codesign --verify --deep --strict $APP
echo "Gebaut und ad hoc signiert: $APP"
