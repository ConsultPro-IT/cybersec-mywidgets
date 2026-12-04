#!/bin/zsh
# Erzeugt App/AppIcon.icns aus Vorschau/Symbol.swift. Aufruf: tools/symbol.sh
set -e
cd "$(dirname "$0")/.."
mkdir -p build App
swiftc -swift-version 5 -target arm64-apple-macos14.0 -parse-as-library -O \
  Basis/Thema.swift Basis/Bausteine.swift Basis/Format.swift Vorschau/Symbol.swift -o build/symbol
./build/symbol build/AppIcon-1024.png
./build/symbol build/AppIcon-ios-1024.png --ios
mkdir -p iOS/App/Assets.xcassets/AppIcon.appiconset
cp build/AppIcon-ios-1024.png iOS/App/Assets.xcassets/AppIcon.appiconset/icon-1024.png

SET=build/AppIcon.iconset
rm -rf $SET && mkdir -p $SET
for gr in 16 32 128 256 512; do
  sips -z $gr $gr build/AppIcon-1024.png --out $SET/icon_${gr}x${gr}.png >/dev/null
  sips -z $((gr*2)) $((gr*2)) build/AppIcon-1024.png --out $SET/icon_${gr}x${gr}@2x.png >/dev/null
done
iconutil -c icns $SET -o App/AppIcon.icns
echo "Icons: App/AppIcon.icns (Mac), iOS/App/Assets.xcassets (iPhone, iPad)"
