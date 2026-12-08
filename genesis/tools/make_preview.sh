#!/bin/bash
# Render orion-cd-bios-preview.mp4: the boot screen with its sound, then the
# test disc starting, from Genesis Plus GX through tools/lr.py.
#   tools/make_preview.sh CORE.so [frames]      (default 420 frames, 7 s)
# Needs ffmpeg, Pillow, and a built testdisc (cd testdisc && ./build.sh).
set -e
core=${1:?usage: make_preview.sh genesis_plus_gx_libretro.so [frames]}
frames=${2:-420}
here=$(cd "$(dirname "$0")/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
shots=$(seq -s, 1 "$frames")
python3 "$here/tools/lr.py" "$core" "$here/orion-cd-bios.bin" "$tmp" \
  --content "$here/testdisc/orion-testdisc.iso" --frames "$frames" --shots "$shots" >/dev/null
fps=$(python3 -c "print(1498/25)")   # NTSC Mega Drive frame rate, 59.92
ffmpeg -v error -y -framerate "$fps" -i "$tmp/f%05d.png" -i "$tmp/audio.wav" \
  -vf "scale=640:448:flags=neighbor" -c:v libx264 -pix_fmt yuv420p -crf 18 \
  -c:a aac -b:a 160k -shortest "$here/orion-cd-bios-preview.mp4"
echo "wrote $here/orion-cd-bios-preview.mp4"
