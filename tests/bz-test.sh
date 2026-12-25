#!/bin/sh
# platform: host-agnostic
set -eu
STEVEDORE_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$STEVEDORE_ROOT/build/lib.sh"
B="$(stevedore_build_dir)"
SD="${STEVEDORE:-$B/stevedore}"
MISMATCH="${STEVEDORE_BZIP2_PIN_MISMATCH:-$B/stevedore-bzip2-pin-mismatch}"
fails=0
fail() { echo "FAIL: $*" >&2; fails=$((fails + 1)); }

[ -x "$SD" ] || { echo "FAIL: no stevedore binary at $SD -- build it with sh build/build.sh, or set STEVEDORE" >&2; exit 1; }

T="$(mktemp -d "${TMPDIR:-/tmp}/bz-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT

pinned="$(tr -d ' \t\n' < "$STEVEDORE_ROOT/components/bzip2/version" 2>/dev/null || :)"
[ "$pinned" = 1.0.8 ] || fail "components/bzip2/version is '$pinned', not the 1.0.8 this test's expectations were written against"

"$SD" --version > /dev/null 2> "$T/version.err" || fail "stevedore --version refused to run with the pinned bzip2: $(cat "$T/version.err")"

if [ -x "$MISMATCH" ]; then
  rc=0; "$MISMATCH" --version > "$T/mismatch.out" 2> "$T/mismatch.err" || rc=$?
  [ "$rc" -eq 1 ] || fail "a stevedore whose bzip2 pin differs from the linked bzip2 exited $rc, not 1"
  [ ! -s "$T/mismatch.out" ] || fail "a stevedore whose bzip2 pin differs from the linked bzip2 wrote output"
  [ "$(cat "$T/mismatch.err")" = "stevedore: linked bzip2 is 1.0.8, 13-Jul-2019, not the pinned 0.0.0-not-the-pin" ] \
    || fail "a stevedore whose bzip2 pin differs from the linked bzip2 said: $(cat "$T/mismatch.err")"
else
  fail "no bzip2 pin-mismatch probe at $MISMATCH -- the build makes it beside stevedore"
fi

[ "$fails" -eq 0 ] || { echo "bz-test: $fails failure(s)" >&2; exit 1; }
echo "bz-test: ok"
