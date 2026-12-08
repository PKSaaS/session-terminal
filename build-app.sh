#!/bin/zsh
# Builds dist/Session Terminal.app (universal: Apple Silicon + Intel) and a zip for releases.
# Needs only the Xcode Command Line Tools (xcode-select --install).
set -euo pipefail
cd "${0:A:h}"
VERSION="${VERSION:-0.2.0}"
APP="dist/Session Terminal.app"
rm -rf build dist && mkdir -p build "$APP/Contents/MacOS" "$APP/Contents/Resources/app"

for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos12.0" macos/main.swift -o "build/SessionTerminal-$arch"
done
lipo -create build/SessionTerminal-arm64 build/SessionTerminal-x86_64 -output "$APP/Contents/MacOS/SessionTerminal"

cp server.py "$APP/Contents/Resources/app/"
cp -R static "$APP/Contents/Resources/app/"
cp macos/AppIcon.icns "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Session Terminal</string>
  <key>CFBundleDisplayName</key><string>Session Terminal</string>
  <key>CFBundleIdentifier</key><string>io.github.pksaas.session-terminal</string>
  <key>CFBundleExecutable</key><string>SessionTerminal</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>MIT License</string>
  <key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
PLIST

codesign --force --deep --sign - "$APP"
ditto -c -k --keepParent "$APP" "dist/Session-Terminal-$VERSION-macOS.zip"
echo "Built $APP and dist/Session-Terminal-$VERSION-macOS.zip"
