#!/bin/sh
# platform: host-agnostic
# usage: sh build/build-updater.sh -- cross-build both updater slices using the verified compiler and pinned SDKs.
set -eu
SELF="$(cd "$(dirname "$0")" && pwd)"
STEVEDORE_ROOT="$(dirname "$SELF")"
. "$SELF/lib.sh"
. "$SELF/msc.sh"
[ -s "$STEVEDORE_ROOT/VERSION" ] || { echo "build-updater: no VERSION file" >&2; exit 1; }
CMAKE="${CMAKE:-$(command -v shipyard-cmake || echo cmake)}"
CL="$(sh "$SELF/fetch-clang22.sh")"
LIPO="$CL/bin/llvm-lipo"; OTOOL="$CL/bin/llvm-otool"; NM="$CL/bin/llvm-nm"; STRINGS="$CL/bin/llvm-strings"
export LIPO OTOOL NM STRINGS
TC="$(dirname "$SHIPYARD_SCRIPTS")/MavericksToolchain.cmake"
W="$(stevedore_build_root)/$(basename "$STEVEDORE_ROOT")-updater"
for s in x86_64:10.9 arm64:11.0; do
  a="${s%%:*}"; floor="${s#*:}"
  "$CMAKE" -S "$STEVEDORE_ROOT/updater" -B "$W/$a" -DCMAKE_OBJC_COMPILER="$CL/bin/clang" \
    -DCMAKE_OBJC_COMPILER_TARGET="$a-apple-macos$floor" -DCMAKE_OBJC_FLAGS=--no-default-config \
    -DCMAKE_EXE_LINKER_FLAGS="--ld-path=$CL/bin/ld64.lld" \
    -DCMAKE_OSX_ARCHITECTURES="$a" -DCMAKE_TOOLCHAIN_FILE="$TC" >&2
  "$CMAKE" --build "$W/$a" >&2
  [ -d "$W/$a/stevedore-updater.app" ] || { echo "build-updater: no $a app" >&2; exit 1; }
done
out="$W/merged/stevedore-updater.app"
rm -rf "$W/merged"; mkdir -p "$W/merged"
sh "$SHIPYARD_SCRIPTS/lipo-merge-tree.sh" --a "$W/x86_64/stevedore-updater.app" \
  --b "$W/arm64/stevedore-updater.app" --out "$out" --require-archs "x86_64 arm64" >&2
printf '%s\n' "$out"
