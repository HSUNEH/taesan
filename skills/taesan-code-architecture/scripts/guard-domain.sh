#!/bin/sh
# Claude Code PreToolUse 훅: 보호 경로(도메인) 파일을 고치려 하면 멈추고 사용자 허락을 받게 한다.
# 보안 장치가 아니라 속도 방지턱이다. 에이전트가 모르고 도메인을 고치는 일을 막는다.
#
# 허락받은 뒤에는 프로젝트 루트에 architecture/.domain-unlocked 파일을 만들면 통과한다.
# 작업과 보고가 끝나면 그 파일을 지운다(.gitignore에 넣는다).
#
# 보호 경로는 architecture/DOMAIN.md 의 "## 보호 경로" 목록, 없으면 DOMAIN_PATHS, 그것도 없으면 domain/.
# 입력: 훅 JSON(stdin). tool_input.file_path(Edit, Write) 또는 notebook_path를 본다.

set -eu

INPUT=$(cat)
FILE=$(printf '%s' "$INPUT" | python3 -c 'import json,sys
d=json.load(sys.stdin).get("tool_input",{})
print(d.get("file_path") or d.get("notebook_path") or "")' 2>/dev/null || true)
[ -n "$FILE" ] || exit 0

ROOT=${CLAUDE_PROJECT_DIR:-$(git rev-parse --show-toplevel 2>/dev/null || pwd)}
DOC="$ROOT/architecture/DOMAIN.md"
[ -f "$ROOT/architecture/.domain-unlocked" ] && exit 0

PATHS=${DOMAIN_PATHS:-}
if [ -z "$PATHS" ] && [ -f "$DOC" ]; then
  PATHS=$(awk '
    /^## /{ on = ($0 ~ /^## 보호 경로/) ; next }
    on && /^- /{ sub(/^- +/, ""); sub(/[ \t].*$/, ""); print }
  ' "$DOC" | tr '\n' ' ')
fi
[ -n "$PATHS" ] || PATHS="domain/"

case "$FILE" in
  "$ROOT"/*) REL=${FILE#"$ROOT"/} ;;
  /*) exit 0 ;;
  *) REL=$FILE ;;
esac

for p in $PATHS; do
  case "$REL" in
    "$p"*|*/"$p"*)
      echo "도메인 파일($REL)이다. 고치기 전에 사용자에게 무엇을 왜 바꾸는지 설명하고 허락을 받는다. 허락을 받았으면 architecture/.domain-unlocked 를 만들고 다시 시도한다. 끝나면 domain-report.sh로 보고하고 그 파일을 지운다." >&2
      exit 2
      ;;
  esac
done
exit 0
