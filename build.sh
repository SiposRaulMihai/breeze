#!/bin/zsh
# Builds Breeze.app into ./build. Usage: ./build.sh
set -e
cd "$(dirname "$0")"

swift build -c release
BIN=$(swift build -c release --show-bin-path)

APP=build/Breeze.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Breeze" "$APP/Contents/MacOS/Breeze"
cp "$BIN/BreezeHelper" "$APP/Contents/Resources/BreezeHelper"

if [ ! -f build/AppIcon.icns ]; then
  swift Resources/make_icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Breeze</string>
  <key>CFBundleDisplayName</key><string>Breeze</string>
  <key>CFBundleIdentifier</key><string>ro.razzzotto.breeze</string>
  <key>CFBundleExecutable</key><string>Breeze</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.1</string>
  <key>CFBundleVersion</key><string>2</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
EOF

codesign --force --sign - "$APP/Contents/Resources/BreezeHelper"
codesign --force --sign - "$APP"
echo "Built $APP"
