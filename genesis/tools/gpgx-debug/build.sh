#!/bin/bash
# Build the Orion debug build of Genesis Plus GX (libretro core, Linux .so).
#   ./build.sh [workdir]      default workdir: ./work
# Clones libretro/Genesis-Plus-GX at the tested commit, adds orion_debug.h,
# applies orion-debug.patch and builds genesis_plus_gx_libretro.so.
set -e
GPGX_URL=https://github.com/libretro/Genesis-Plus-GX.git
GPGX_COMMIT=51348f65738b0c75f4b8b4488fbc67645e3769af   # tested 2026-12-07
here=$(cd "$(dirname "$0")" && pwd)
work=${1:-$here/work}
if [ ! -d "$work/.git" ]; then
  git clone -q "$GPGX_URL" "$work"
fi
cd "$work"
git fetch -q origin "$GPGX_COMMIT" 2>/dev/null || true
git checkout -q -f "$GPGX_COMMIT"
git clean -q -fd libretro core
cp "$here/orion_debug.h" libretro/orion_debug.h
git apply "$here/orion-debug.patch"
make -f Makefile.libretro -j"$(nproc)" >build.log 2>&1 || { tail -20 build.log; exit 1; }
cp genesis_plus_gx_libretro.so "$here/genesis_plus_gx_orion_debug.so"
echo "built $here/genesis_plus_gx_orion_debug.so"
