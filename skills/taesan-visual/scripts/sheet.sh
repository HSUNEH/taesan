#!/bin/sh
# 이미지 여러 장을 격자로 이어 붙인 비교 이미지를 만든다. 칸 너비 480px, 칸 높이는 가장 긴 이미지에 맞춘다.
#   sh sheet.sh <출력.png> <열 수> <이미지...>
#   예) 위 줄 레퍼런스, 아래 줄 결과:  sh sheet.sh cmp.png 5 ref/d_scroll_*.png out/r3/d_scroll_*.png
set -e
OUT=$1; COLS=$2; shift 2 2>/dev/null || true
[ -n "$OUT" ] && [ -n "$COLS" ] && [ $# -gt 0 ] || { echo "usage: sh sheet.sh <out.png> <cols> <images...>"; exit 2; }
command -v ffmpeg >/dev/null || { echo "✗ ffmpeg가 필요합니다"; exit 1; }
N=$#; W=480; GAP=10
H=0
for f in "$@"; do
  h=$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height -of csv=p=0 "$f" | awk -F, -v w=$W '{printf "%d", w*$2/$1}')
  [ "$h" -gt "$H" ] && H=$h
done
H=$(( (H + 1) / 2 * 2 ))
FILT=""; INS=""; LAYOUT=""; i=0
for f in "$@"; do
  FILT="$FILT[$i:v]scale=$W:-2,pad=$W:$H:0:0:white,setsar=1[v$i];"
  INS="$INS[v$i]"
  x=$(( (i % COLS) * (W + GAP) )); y=$(( (i / COLS) * (H + GAP) ))
  LAYOUT="$LAYOUT${LAYOUT:+|}${x}_${y}"
  i=$((i+1))
done
set -- "$@"
ARGS=""
for f in "$@"; do ARGS="$ARGS -i '$f'"; done
if [ "$N" -eq 1 ]; then
  eval ffmpeg -v error -y $ARGS -filter_complex "\"${FILT%;}\"" -map "'[v0]'" "'$OUT'"
else
  eval ffmpeg -v error -y $ARGS -filter_complex "\"${FILT}${INS}xstack=inputs=$N:layout=$LAYOUT:fill=white\"" "'$OUT'"
fi
echo "$OUT (${N}장, ${COLS}열)"
