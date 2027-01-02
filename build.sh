#!/bin/sh
# Baut Escaso.app; braucht nur die Command Line Tools.
set -e
cd "$(dirname "$0")"
mkdir -p Escaso.app/Contents/MacOS Escaso.app/Contents/Resources
cp AppIcon.icns Escaso.app/Contents/Resources/
cat > Escaso.app/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Escaso</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleIdentifier</key><string>com.kagemann.escaso</string>
<key>CFBundleName</key><string>Escaso</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSCalendarsFullAccessUsageDescription</key><string>Für die Seite „Nächster Termin“. Escaso liest nur, ändert nichts, und deine Termine bleiben auf dem Mac.</string>
<key>NSLocationUsageDescription</key><string>Für Flug, Wetter, Luft, Sonne, Mond und ISS. Der Standort wird nur auf rund 10 km gerundet verschickt.</string>
<key>NSLocationWhenInUseUsageDescription</key><string>Für Flug, Wetter, Luft, Sonne, Mond und ISS. Der Standort wird nur auf rund 10 km gerundet verschickt.</string>
</dict></plist>
PLIST
swiftc -O -target "$(uname -m)-apple-macos14.0" Sources/*.swift -o Escaso.app/Contents/MacOS/Escaso
# Mit einem festen Zertifikat erkennt macOS die App nach jedem Bauen wieder und behält die Standortfreigabe.
identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ { print $2; exit }')
[ -n "$identity" ] || echo "Kein Apple-Development-Zertifikat gefunden, signiere ad hoc."
codesign --force --sign "${identity:--}" Escaso.app
