#!/bin/bash
# 더블클릭하면 FOCUS.app을 만들어 응용 프로그램 폴더에 넣고 실행합니다. 처음 한 번만 필요합니다.
cd "$(dirname "$0")"
echo "FOCUS 설치를 시작합니다…"

if ! xcode-select -p >/dev/null 2>&1; then
  echo ""
  echo "앱을 만드는 데 필요한 Apple 개발 도구가 없습니다."
  echo "곧 뜨는 창에서 '설치'를 누르고, 설치가 끝나면 이 파일을 다시 더블클릭하세요."
  xcode-select --install
  read -n 1 -s -r -p "아무 키나 누르면 창을 닫습니다."
  exit 0
fi

chmod +x make-app.sh
if ! ./make-app.sh; then
  echo ""
  echo "빌드에 실패했습니다. 위의 error: 줄을 복사해서 개발자에게 보내주세요."
  read -n 1 -s -r -p "아무 키나 누르면 창을 닫습니다."
  exit 1
fi

DEST="/Applications"
if [ ! -w "$DEST" ]; then
  DEST="$HOME/Applications"
  mkdir -p "$DEST"
fi
if [ -d "$DEST/FOCUS.app" ]; then
  # 데이터는 ~/Library/Application Support/FOCUS 에 있어 앱을 바꿔도 지워지지 않습니다.
  rm -rf "$DEST/FOCUS.app"
fi
cp -R build/FOCUS.app "$DEST/"
# Refresh Finder/Dock icon caches for the new icon.
touch "$DEST/FOCUS.app"
echo ""
echo "완료! $DEST/FOCUS.app 에 설치했습니다. 이제 Launchpad나 응용 프로그램 폴더에서 클릭해서 여세요."
open "$DEST/FOCUS.app"
sleep 2
