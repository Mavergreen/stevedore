#!/bin/sh
# platform: host-agnostic
#   usage: sh build/fetch-bzip2.sh DEST
#          Replaces DEST with a fresh extraction of the bzip2 release pinned by components/bzip2/version
#          and components/bzip2/sha256. The tarball is cached in
#          ${MAVERICKS_SOURCE_CACHE:-$HOME/Library/Caches/mavericks-sources} and verified there, so a
#          second run needs no network. BZIP2_RELEASES replaces https://sourceware.org/pub/bzip2.
set -eu
[ $# -eq 1 ] || { echo "usage: sh build/fetch-bzip2.sh DEST" >&2; exit 2; }
DEST="$1"
SELF="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$SELF")"
. "$SELF/msc.sh"
. "$SHIPYARD_SCRIPTS/mavericks_fetch.sh"
ver="$(cat "$ROOT/components/bzip2/version")"
sha="$(cat "$ROOT/components/bzip2/sha256")"
tarball="bzip2-$ver.tar.gz"
url="${BZIP2_RELEASES:-https://sourceware.org/pub/bzip2}/$tarball"
cache="${MAVERICKS_SOURCE_CACHE:-$HOME/Library/Caches/mavericks-sources}"
x="$(shipyard_fetch_extract "$url" "$sha" "$cache" "$tarball")" || {
  echo "fetch-bzip2: could not fetch and verify $url against components/bzip2/sha256 -- if components/bzip2/version moved, run sh build/pin-bzip2.sh" >&2
  exit 1
}
[ -f "$x/bzip2-$ver/bzlib.h" ] || { rm -rf "$x"; echo "fetch-bzip2: $tarball holds no bzip2-$ver/bzlib.h" >&2; exit 1; }
rm -rf "$DEST"
mkdir -p "$(dirname "$DEST")"
mv "$x/bzip2-$ver" "$DEST"
rm -rf "$x"
printf '%s\n' "$DEST"
