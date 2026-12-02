#!/bin/sh
# 영상 레퍼런스(spottedinprod 클립 등)에서 프레임을 고르게 뽑는다.
#   sh frames.sh <영상 파일|URL> <출력 폴더> [개수=12]
set -e
IN=$1; OUT=$2; N=${3:-12}
[ -n "$IN" ] && [ -n "$OUT" ] || { echo "usage: sh frames.sh <video|url> <outdir> [count]"; exit 2; }
command -v ffmpeg >/dev/null || { echo "✗ ffmpeg가 필요합니다"; exit 1; }
mkdir -p "$OUT"
case "$IN" in http*) curl -fsSL "$IN" -o "$OUT/source.mp4"; IN="$OUT/source.mp4";; esac
DUR=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$IN")
FPS=$(awk -v n="$N" -v d="$DUR" 'BEGIN{printf "%.4f", n/d}')
ffmpeg -v error -y -i "$IN" -vf "fps=$FPS" -frames:v "$N" "$OUT/frame_%02d.png"
ls "$OUT"/frame_*.png | wc -l | xargs echo "frames:"
