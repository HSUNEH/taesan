#!/bin/sh
# taesan-visual: 캡처에 쓸 Playwright와 Chromium을 ~/.cache/taesan-visual 에 받는다. 프로젝트에는 아무것도 추가하지 않는다.
#   sh setup.sh          설치 또는 확인
set -e
HOME_DIR=${TAESAN_VISUAL_HOME:-$HOME/.cache/taesan-visual}
command -v node >/dev/null || { echo "✗ Node.js가 필요합니다 (18 이상)"; exit 1; }
mkdir -p "$HOME_DIR"
if [ ! -f "$HOME_DIR/node_modules/playwright/package.json" ]; then
  echo "↓ Playwright 설치: $HOME_DIR"
  (cd "$HOME_DIR" && [ -f package.json ] || echo '{"private":true}' > "$HOME_DIR/package.json")
  (cd "$HOME_DIR" && npm install --silent --no-audit --no-fund playwright@1.49.1)
fi
echo "↓ Chromium 확인 (이미 있으면 건너뜀)"
(cd "$HOME_DIR" && npx --no-install playwright install chromium >/dev/null)
command -v ffmpeg >/dev/null || echo "! ffmpeg가 없습니다. 영상 레퍼런스(frames.sh)와 비교 이미지(sheet.sh)에 필요합니다. macOS: brew install ffmpeg"
echo "OK $HOME_DIR"
