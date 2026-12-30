#!/bin/bash
# Builds "build/Who Asked.app".
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product WhoAsked
APP="build/Who Asked.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/WhoAsked" "$APP/Contents/MacOS/WhoAsked"
cp scripts/uninstall.sh "$APP/Contents/Resources/uninstall.sh"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.who-asked</string>
  <key>CFBundleName</key><string>Who Asked</string>
  <key>CFBundleExecutable</key><string>WhoAsked</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.4</string>
  <key>LSUIElement</key><true/>
  <key>LSMultipleInstancesProhibited</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force --sign - "$APP"
echo "Built $APP"
