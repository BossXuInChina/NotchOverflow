#!/usr/bin/env bash
set -euo pipefail

DIR="$(cd "$(dirname "$0")" && pwd)"
APP_PATH="${APP_PATH:-$DIR/build/NotchOverflow.app}"
mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Resources"
binary="$APP_PATH/Contents/MacOS/NotchOverflow"

swiftc -O -target "$(uname -m)-apple-macosx13.0" "$DIR/CollapseLayout.swift" "$DIR/BonePanel.swift" "$DIR/Pup.swift" "$DIR/NotchOverflow.swift" -o "$binary" \
  -framework WebKit -framework Cocoa -framework ApplicationServices

cp "$DIR/BoneMenu.html" "$APP_PATH/Contents/Resources/"
cp "$DIR/Assets/NotchOverflow.icns" "$APP_PATH/Contents/Resources/"

cat > "$APP_PATH/Contents/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIconFile</key>
  <string>NotchOverflow.icns</string>
  <key>CFBundleExecutable</key>
  <string>NotchOverflow</string>
  <key>CFBundleIdentifier</key>
  <string>com.local.notchoverflow</string>
  <key>CFBundleName</key>
  <string>NotchOverflow</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>1.4.4</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
EOF

codesign --force --deep --sign - "$APP_PATH"
codesign --verify --strict "$APP_PATH"
echo "Built $APP_PATH"
