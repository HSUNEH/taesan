#!/bin/sh
# 기존 위반 개수가 늘지 않게 묶는다.
#
# 사용법 (프로젝트 루트에서):
#   sh architecture/ratchet.sh            검사. 어느 패턴이든 기준선보다 많으면 실패(exit 1)
#   sh architecture/ratchet.sh --update   지금 개수로 기준선을 다시 쓴다. 늘어난 패턴이 있으면 거부
#   sh architecture/ratchet.sh --init     기준선이 없을 때 처음 한 번 만든다
#
# 규칙 파일 architecture/ratchet.tsv (탭으로 구분, # 줄은 주석):
#   이름<TAB>정규식(POSIX ERE. \b, \d 는 안 된다)<TAB>경로(git pathspec, 공백으로 여러 개)<TAB>고치는 법
# 기준선 파일 architecture/ratchet-baseline.tsv:
#   이름<TAB>개수
#
# git이 추적하는 파일만 센다(git grep). 줄 단위로 센다.

set -eu

DIR=${RATCHET_DIR:-architecture}
RULES="$DIR/ratchet.tsv"
BASE="$DIR/ratchet-baseline.tsv"
MODE=${1:-check}

[ -f "$RULES" ] || { echo "ratchet: $RULES 이 없다" >&2; exit 2; }
git rev-parse --git-dir >/dev/null 2>&1 || { echo "ratchet: git 저장소 안에서 돌린다" >&2; exit 2; }

TAB=$(printf '\t')

# 칸이 모자란 줄이 있으면 빈 정규식이 모든 줄에 걸린다. 먼저 막는다.
awk -F'\t' -v f="$RULES" '
  /^#/ || /^[[:space:]]*$/ { next }
  NF < 4 || $2 == "" { printf "ratchet: %s %d번째 줄은 탭으로 나뉜 칸(이름, 정규식, 경로, 고치는 법)이 4개가 아니다\n", f, NR; bad = 1 }
  END { exit bad }
' "$RULES" >&2 || exit 2
CUR=$(mktemp)
trap 'rm -f "$CUR"' EXIT

# 지금 개수 세기
grep -v '^#' "$RULES" | grep -v '^[[:space:]]*$' | while IFS="$TAB" read -r name regex paths fix; do
  # shellcheck disable=SC2086
  n=$(git grep -h -E -e "$regex" -- $paths 2>/dev/null | wc -l | tr -d ' ')
  printf '%s\t%s\n' "$name" "$n" >>"$CUR"
done

base_of() {
  [ -f "$BASE" ] || { echo ""; return; }
  awk -F'\t' -v k="$1" '$1==k{print $2}' "$BASE"
}
fix_of() {
  awk -F'\t' -v k="$1" '$1==k{print $4}' "$RULES"
}

case "$MODE" in
  --init)
    [ -f "$BASE" ] && { echo "ratchet: 기준선이 이미 있다. 갱신은 --update" >&2; exit 2; }
    cp "$CUR" "$BASE"
    echo "ratchet: 기준선을 만들었다 ($BASE)"
    cat "$BASE"
    ;;
  --update)
    [ -f "$BASE" ] || { echo "ratchet: 기준선이 없다. 처음이면 --init" >&2; exit 2; }
    up=0
    while IFS="$TAB" read -r name n; do
      b=$(base_of "$name")
      if [ -n "$b" ] && [ "$n" -gt "$b" ]; then
        echo "ratchet: $name 이 $b → $n 으로 늘었다. 늘어난 것을 기준선에 넣지 않는다" >&2
        up=1
      fi
    done <"$CUR"
    [ "$up" -eq 0 ] || exit 1
    cp "$CUR" "$BASE"
    echo "ratchet: 기준선을 낮췄다"
    cat "$BASE"
    ;;
  check|--check)
    fail=0
    lower=0
    while IFS="$TAB" read -r name n; do
      b=$(base_of "$name")
      [ -n "$b" ] || b=0
      if [ "$n" -gt "$b" ]; then
        echo "ratchet: FAIL $name  기준선 $b → 지금 $n"
        echo "  고치는 법: $(fix_of "$name")"
        fail=1
      elif [ "$n" -lt "$b" ]; then
        echo "ratchet: $name  $b → $n 으로 줄었다. sh $DIR/ratchet.sh --update 로 기준선을 낮춘다"
        lower=1
      fi
    done <"$CUR"
    if [ "$fail" -eq 1 ]; then
      echo "ratchet: 새 위반이 생겼다. 위반을 지운다. 기준선을 올리지 않는다" >&2
      exit 1
    fi
    [ "$lower" -eq 1 ] || echo "ratchet: ok"
    ;;
  *)
    echo "사용법: sh $DIR/ratchet.sh [--init|--update]" >&2
    exit 2
    ;;
esac
