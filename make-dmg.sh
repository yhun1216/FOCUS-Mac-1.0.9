#!/bin/bash
# FOCUS Mac 1.0.9 — 받은 사람이 바로 쓰는 설치 디스크 이미지(DMG)를 만듭니다.
# Usage: ./make-dmg.sh   → build/FOCUS-<version>-mac.dmg
# 안에 FOCUS.app(Apple Silicon + Intel 공용)과 "응용 프로그램" 바로가기가 들어 있어서,
# 열고 FOCUS를 응용 프로그램으로 끌어다 놓으면 끝입니다. 따로 설치할 것은 없습니다(macOS 14 이상).
set -euo pipefail
cd "$(dirname "$0")"

UNIVERSAL=1 ./make-app.sh
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' build/FOCUS.app/Contents/Info.plist)"
STAGE="$(mktemp -d "${TMPDIR:-/tmp}/focus-dmg.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT

ditto build/FOCUS.app "$STAGE/FOCUS.app"
ln -s /Applications "$STAGE/응용 프로그램"
cat > "$STAGE/처음 여는 방법.txt" <<'TXT'
FOCUS 설치 (따로 깔 것 없음 · macOS 14 이상)

1. FOCUS 아이콘을 옆의 "응용 프로그램" 폴더로 끌어다 놓으세요.
2. Launchpad나 응용 프로그램 폴더에서 FOCUS를 여세요.
3. "확인되지 않은 개발자" 창이 뜨면:
   - macOS 14: FOCUS를 우클릭 → 열기 → 열기
   - macOS 15 이상: 시스템 설정 → 개인정보 보호 및 보안 → 맨 아래 "그래도 열기"
   (개인이 만든 앱이라 Apple 공증이 없어서 처음 한 번만 뜨는 안내예요.)
4. 화면 오른쪽 위 메뉴 막대에 FOCUS가 나타납니다. 누르면 오늘 할 일과 타이머가 열려요.

내 기록은 ~/Library/Application Support/FOCUS 폴더에만 저장되고 인터넷으로 보내지 않아요.
글꼴 라이선스: FOCUS.app/Contents/Resources/Fonts 의 OFL 파일 (모두 SIL OFL 1.1).
TXT

DMG="build/FOCUS-${VERSION}-mac.dmg"
rm -f "$DMG"
hdiutil create -volname "FOCUS ${VERSION}" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
echo "완료: $DMG"
