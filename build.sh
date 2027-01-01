#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_DIR="${ROOT_DIR}/PenPad.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
WEB_DEST="${RESOURCES_DIR}/Web"

echo "Building PenPad.app..."
rm -rf "${APP_DIR}"
mkdir -p "${MACOS_DIR}" "${WEB_DEST}"

swiftc \
  -swift-version 5 \
  -O \
  -o "${MACOS_DIR}/PenPad" \
  "${ROOT_DIR}"/Sources/PenPadMac/*.swift \
  -framework AppKit \
  -framework CoreGraphics \
  -framework Network \
  -framework CoreImage \
  -framework ApplicationServices \
  -framework Vision \
  -framework ImageIO

cat > "${CONTENTS_DIR}/Info.plist" << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleExecutable</key>
  <string>PenPad</string>
  <key>CFBundleIdentifier</key>
  <string>com.sara.penpad</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>PenPad</string>
  <key>CFBundleDisplayName</key>
  <string>PenPad</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleIconFile</key>
  <string>AppIcon</string>
  <key>CFBundleShortVersionString</key>
  <string>1.4.0</string>
  <key>CFBundleVersion</key>
  <string>8</string>
  <key>LSMinimumSystemVersion</key>
  <string>13.0</string>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSLocalNetworkUsageDescription</key>
  <string>PenPad uses your local Wi-Fi and peer-to-peer connection to link your iPad stylus to this Mac with low latency.</string>
  <key>NSBonjourServices</key>
  <array>
    <string>_http._tcp</string>
    <string>_penpad._tcp</string>
  </array>
</dict>
</plist>
EOF

cp -R "${ROOT_DIR}/Web/"* "${WEB_DEST}/"

if [ -f "${ROOT_DIR}/Assets/AppIcon.icns" ]; then
  cp "${ROOT_DIR}/Assets/AppIcon.icns" "${RESOURCES_DIR}/AppIcon.icns"
fi

codesign --force --deep --sign - "${APP_DIR}"
echo "Built and signed ${APP_DIR}"
