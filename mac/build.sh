#!/bin/bash
# Compila e monta build/Drop.app
set -euo pipefail
cd "$(dirname "$0")"
APP=build/Drop.app
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/Drop.iconset
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macosx26.0 Sources/*.swift -o "$APP/Contents/MacOS/Drop"
swift icon.swift build/Drop.iconset
iconutil -c icns build/Drop.iconset -o "$APP/Contents/Resources/Drop.icns"
rm -rf build/Drop.iconset
cp vendor/yt-dlp_macos "$APP/Contents/Resources/yt-dlp"
cp vendor/ffmpeg vendor/ffprobe vendor/qjs "$APP/Contents/Resources/"
[ ! -d ../licenses ] || cp -R ../licenses "$APP/Contents/Resources/"   # existe só no repositório
ENGINE=$(vendor/yt-dlp_macos --ignore-config --version)
cat > "$APP/Contents/Info.plist" <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.drop.app</string>
<key>CFBundleName</key><string>Drop</string>
<key>CFBundleExecutable</key><string>Drop</string>
<key>CFBundleIconFile</key><string>Drop</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.4.1</string>
<key>CFBundleVersion</key><string>6</string>
<key>DropEngineVersion</key><string>$ENGINE</string>
<key>CFBundleDevelopmentRegion</key><string>pt-BR</string>
<key>CFBundleLocalizations</key><array><string>pt-BR</string><string>en</string></array>
<key>LSMinimumSystemVersion</key><string>26.0</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsArbitraryLoadsInWebContent</key><true/><key>NSAllowsArbitraryLoadsForMedia</key><true/><key>NSAllowsLocalNetworking</key><true/></dict>
<key>CFBundleURLTypes</key><array><dict>
<key>CFBundleURLName</key><string>local.drop.url</string>
<key>CFBundleURLSchemes</key><array><string>drop</string></array>
</dict></array>
</dict></plist>
P
for f in yt-dlp ffmpeg ffprobe qjs; do codesign --force -s - "$APP/Contents/Resources/$f"; done
codesign --force -s - "$APP"
echo "Pronto: $APP"
