#!/bin/sh
# 보호 경로(도메인)의 변경을 뽑는다. 에이전트는 이 출력을 읽고 사용자에게 쉬운 말로 보고한다.
#
# 사용법 (프로젝트 루트에서):
#   sh domain-report.sh [기준=HEAD]
#     기준과 지금 작업 트리(커밋 안 한 변경 포함)를 비교한다.
#     브랜치 전체를 보려면 기준에 main 이나 merge-base를 준다:  sh domain-report.sh "$(git merge-base main HEAD)"
#
# 보호 경로는 architecture/DOMAIN.md 의 "## 보호 경로" 아래 "- 경로" 줄에서 읽는다.
# 없으면 DOMAIN_PATHS 환경변수(공백 구분)를 쓰고, 그것도 없으면 domain/ 을 찾는다.

set -eu

BASE=${1:-HEAD}
DOC=${DOMAIN_DOC:-architecture/DOMAIN.md}

git rev-parse --git-dir >/dev/null 2>&1 || { echo "domain-report: git 저장소 안에서 돌린다" >&2; exit 2; }

PATHS=${DOMAIN_PATHS:-}
if [ -z "$PATHS" ] && [ -f "$DOC" ]; then
  PATHS=$(awk '
    /^## /{ on = ($0 ~ /^## 보호 경로/) ; next }
    on && /^- /{ sub(/^- +/, ""); sub(/[ \t].*$/, ""); print }
  ' "$DOC" | tr '\n' ' ')
fi
if [ -z "$PATHS" ]; then
  PATHS=$(git ls-files | grep -E '(^|/)domain/' | sed -E 's#(^|.*/)domain/.*#\1domain/#' | sort -u | tr '\n' ' ')
fi
[ -n "$PATHS" ] || { echo "domain-report: 보호 경로를 찾지 못했다. DOMAIN.md에 '## 보호 경로'를 쓰거나 DOMAIN_PATHS를 준다" >&2; exit 2; }

echo "# 보호 경로: $PATHS"
echo "# 기준: $BASE"
echo

# shellcheck disable=SC2086
CHANGED=$(git diff --name-status "$BASE" -- $PATHS; git ls-files --others --exclude-standard -- $PATHS | sed 's/^/A\t/')
if [ -z "$CHANGED" ]; then
  echo "보호 경로에 바뀐 것이 없다."
  exit 0
fi

echo "## 바뀐 파일 (A 추가, M 수정, D 삭제, R 이름 변경)"
echo "$CHANGED"
echo
echo "## 변경 통계"
# shellcheck disable=SC2086
git diff --stat "$BASE" -- $PATHS || true
echo
echo "## 변경 내용"
# shellcheck disable=SC2086
git diff -U5 "$BASE" -- $PATHS || true
for f in $(git ls-files --others --exclude-standard -- $PATHS); do
  echo
  echo "### 새 파일: $f"
  cat "$f"
done

if [ -f "$DOC" ]; then
  echo
  # shellcheck disable=SC2086
  if git diff --quiet "$BASE" -- "$DOC" 2>/dev/null; then
    echo "## 주의: $DOC 는 바뀌지 않았다. 규칙이 바뀌었다면 DOMAIN.md의 해당 줄과 변경 기록도 고친다."
  else
    echo "## $DOC 도 바뀌었다."
  fi
fi
