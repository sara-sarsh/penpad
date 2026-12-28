#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
APP_SRC="${ROOT_DIR}/PenPad.app"
APP_DEST="/Applications/PenPad.app"

echo "1/4 Building PenPad.app..."
chmod +x "${ROOT_DIR}/build.sh"
"${ROOT_DIR}/build.sh"

echo "2/4 Stopping any running PenPad instance..."
pkill -x PenPad || true
sleep 0.5

echo "3/4 Installing to ${APP_DEST}..."
rm -rf "${APP_DEST}"
ditto "${APP_SRC}" "${APP_DEST}"
codesign --verify --deep --strict "${APP_DEST}"

echo "4/4 Launching ${APP_DEST}..."
open "${APP_DEST}"

cat << 'EOF'

✅ PenPad is installed at /Applications/PenPad.app and running!

First-time Accessibility setup (EN):
  System Settings → Privacy & Security → Accessibility
  Remove any old PenPad entry with (-), add /Applications/PenPad.app with (+),
  enable the toggle, then click "Restart PenPad".

تنظیم دسترسی Accessibility (FA):
  در System Settings → Privacy & Security → Accessibility
  اگر مورد قدیمی PenPad وجود دارد با (-) حذف کنید، سپس /Applications/PenPad.app را با (+)
  اضافه و تیک آن را روشن کنید و در پنجره برنامه «ریستارت PenPad» را بزنید.
EOF
