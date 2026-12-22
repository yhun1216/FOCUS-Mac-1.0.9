#!/bin/bash
# Builds FOCUS.app from the Swift package (Apple Silicon / Intel, macOS 14+).
# Usage: ./make-app.sh   → creates ./build/FOCUS.app
set -euo pipefail
cd "$(dirname "$0")"

# UNIVERSAL=1 ./make-app.sh builds one app for both Apple Silicon and Intel Macs (used for the DMG).
if [[ "${UNIVERSAL:-0}" == "1" ]]; then
  swift build -c release --product FocusMac --arch arm64 --arch x86_64
  BIN="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)/FocusMac"
else
  swift build -c release --product FocusMac
  BIN="$(swift build -c release --show-bin-path)/FocusMac"
fi

APP="build/FOCUS.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/FOCUS"
mkdir -p "$APP/Contents/Resources/Fonts"
cp Fonts/*.ttf Fonts/*.txt "$APP/Contents/Resources/Fonts/"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>FOCUS</string>
  <key>CFBundleDisplayName</key><string>FOCUS</string>
  <key>CFBundleIdentifier</key><string>app.focus.student.mac</string>
  <key>CFBundleExecutable</key><string>FOCUS</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.9</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>ko</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>ATSApplicationFontsPath</key><string>Fonts</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
</dict>
</plist>
PLIST

# Ad-hoc signature so macOS allows notifications and launching locally.
codesign --force --deep --sign - "$APP"
echo "완료: $APP"
echo "처음 실행 시 차단되면 Finder에서 FOCUS.app을 우클릭 → 열기를 선택하세요."
