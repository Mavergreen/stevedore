#!/bin/sh
# platform: host-agnostic
#   usage: sh tests/apple/update-pkgs-test.sh
#          Reads Apple's own Mac OS X 10.9 update pkgs, whose Bom and PackageInfo are bzip2 xar entries and
#          whose Payload is a stored bzip2 cpio, with the stevedore under test. Run by hand: the first run
#          fetches about 1.3 GB from swcdn.apple.com into the source cache, verified by the SHA-256s below, and
#          run-repo-tests.sh never runs it. Nothing fetched is committed.
set -eu
STEVEDORE_ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
. "$STEVEDORE_ROOT/build/lib.sh"
. "$STEVEDORE_ROOT/build/msc.sh"
. "$SHIPYARD_SCRIPTS/mavericks_fetch.sh"
B="$(stevedore_build_dir)"
SD="${STEVEDORE:-$B/stevedore}"
CACHE="${MAVERICKS_SOURCE_CACHE:-$HOME/Library/Caches/mavericks-sources}"
fails=0
fail() { echo "FAIL: $*" >&2; fails=$((fails + 1)); }

[ -x "$SD" ] || { echo "FAIL: no stevedore binary at $SD -- build it with sh build/build.sh, or set STEVEDORE" >&2; exit 1; }
command -v cpio > /dev/null 2>&1 || { echo "FAIL: needs cpio to list a Payload" >&2; exit 1; }

T="$(mktemp -d "${TMPDIR:-/tmp}/apple-update-pkgs.XXXXXX")"
trap 'chmod -R u+rwx "$T" 2>/dev/null; rm -rf "$T"' EXIT

check() {  # check <name> <url> <sha256> <component identifier> [<member the Payload must list>]
  shipyard_fetch_verified "$2" "$3" "$CACHE" "$1" || { fail "could not fetch $1 verified against $3: $shipyard_fetch_why"; return; }
  pkg="$CACHE/$1"
  rc=0; "$SD" expand "$pkg" "$T/$1" 2> "$T/err" || rc=$?
  [ "$rc" -eq 0 ] || { fail "expand of $1 exited $rc: $(cat "$T/err")"; return; }
  grep -qF "identifier=\"$4\"" "$T/$1/PackageInfo" || fail "$1's PackageInfo does not name $4"
  [ -s "$T/$1/Bom" ] || fail "$1's Bom expanded empty"
  "$SD" toc "$pkg" > "$T/toc" 2> "$T/err" || fail "toc of $1 exited $?: $(cat "$T/err")"
  [ "$(grep -o 'application/x-bzip2' "$T/toc" | wc -l | tr -d ' ')" -ge 2 ] || fail "toc of $1 shows fewer than two bzip2 entries"
  rm -f "$T/sd.rc"
  { "$SD" decompress < "$T/$1/Payload" 2> "$T/err" || echo $? > "$T/sd.rc"; } | cpio -it --quiet > "$T/list" 2>/dev/null \
    || fail "cpio could not list $1's Payload"
  [ ! -f "$T/sd.rc" ] || fail "decompress of $1's Payload exited $(cat "$T/sd.rc"): $(cat "$T/err")"
  n="$(grep -c . "$T/list" || :)"
  [ "$n" -gt 1000 ] || fail "$1's Payload lists $n members, not more than 1000"
  if [ $# -ge 5 ]; then grep -qx "$5" "$T/list" || fail "$1's Payload does not list $5"; fi
  echo "   $1: $n members"
  rm -rf "$T/$1"
}

check SecUpd2016-004Mavericks.pkg \
  https://swcdn.apple.com/content/downloads/63/01/041-88446-A_AI0EXM8N26/wlglj8xbhacww0zt8rtv5n1o9dkpl72ozq/SecUpd2016-004Mavericks.pkg \
  fd71517772928b35e773276b300ef30e0d264ed9d030bf3862625cab5513d1b5 \
  com.apple.pkg.update.security.2016-004Mavericks.13F1911 \
  ./usr/lib/libxml2.2.dylib
check OSXUpdCombo10.9.5.pkg \
  https://swcdn.apple.com/content/downloads/41/12/041-84840-A_9NPY3QLRS5/ra9ws3o97ddxpk5terpvq4j7994ex3582a/OSXUpdCombo10.9.5.pkg \
  4c098738e57bab188aeedf8c7a6498a2c8ef004ff061e752decfe6c806d75452 \
  com.apple.pkg.update.os.10.9.5.13F34.combo \
  ./System/Library/Frameworks/AppKit.framework/Versions/C/AppKit

[ "$fails" -eq 0 ] || { echo "apple-update-pkgs: $fails failure(s)" >&2; exit 1; }
echo "apple-update-pkgs: ok"
