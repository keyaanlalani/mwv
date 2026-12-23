#!/bin/sh
set -e
cd "$(dirname "$0")"
rm -rf build && A=build/Snowfall.app/Contents && mkdir -p $A/MacOS
echo "Building Snowfall..."
for arch in arm64 x86_64; do
  swiftc -O -target $arch-apple-macos14.0 main.swift -o build/$arch
done
lipo -create build/arm64 build/x86_64 -output $A/MacOS/Snowfall
cat > $A/Info.plist <<P
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Snowfall</string>
<key>CFBundleIdentifier</key><string>app.snowfall.mac</string>
<key>CFBundleName</key><string>Snowfall</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
P
codesign --force -s - build/Snowfall.app

# Disk image with a drag-to-Applications shortcut
mkdir build/dmg && cp -R build/Snowfall.app build/dmg/ && ln -s /Applications build/dmg/Applications
hdiutil create -quiet -volname Snowfall -srcfolder build/dmg -ov -format UDZO Snowfall.dmg

# Install and start
pkill -x Snowfall || true
rm -rf /Applications/Snowfall.app
cp -R build/Snowfall.app /Applications/
open /Applications/Snowfall.app
echo "Done. Look for the snowflake in your menu bar."
