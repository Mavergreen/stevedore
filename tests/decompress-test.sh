#!/bin/sh
# platform: host-agnostic
set -eu
STEVEDORE_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$STEVEDORE_ROOT/build/lib.sh"
B="$(stevedore_build_dir)"
SD="${STEVEDORE:-$B/stevedore}"
GZ="$STEVEDORE_ROOT/tests/fixtures/gz"
BZ="$STEVEDORE_ROOT/tests/fixtures/bz"
. "$GZ/inputs.sh"
fails=0
fail() { echo "FAIL: $*" >&2; fails=$((fails + 1)); }

[ -x "$SD" ] || { echo "FAIL: no stevedore binary at $SD -- build it with sh build/build.sh, or set STEVEDORE" >&2; exit 1; }

T="$(mktemp -d "${TMPDIR:-/tmp}/decompress-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT

while read -r sum name; do
  [ "$(gz_sha256 "$BZ/$name")" = "$sum" ] || fail "tests/fixtures/bz/$name is not the fixture tests/fixtures/bz/sha256 records"
done < "$BZ/sha256"

gz_inputs "$GZ" "$T"

decompresses_to() {  # decompresses_to <fixture> <expected bytes> <label>
  rc=0; "$SD" decompress < "$1" > "$T/out" 2> "$T/err" || rc=$?
  [ "$rc" -eq 0 ] || { fail "decompress of $3 exited $rc: $(cat "$T/err")"; return; }
  cmp -s "$T/out" "$2" || fail "decompress of $3 is not its input"
  [ ! -s "$T/err" ] || fail "decompress of $3 wrote to stderr: $(cat "$T/err")"
}
for name in empty one-byte random-1mib toc-text; do
  decompresses_to "$BZ/$name.bz2" "$T/$name" "tests/fixtures/bz/$name.bz2"
  decompresses_to "$GZ/$name.gz" "$T/$name" "tests/fixtures/gz/$name.gz"
done
cat "$BZ/random-1mib.bz2" | "$SD" decompress > "$T/piped" 2> "$T/err" \
  && cmp -s "$T/piped" "$T/random-1mib" || fail "decompress from a pipe is not the input: $(cat "$T/err")"

refused() {  # refused <input file> <expected stderr> <label> [<largest allowed output>]
  rc=0; "$SD" decompress < "$1" > "$T/out" 2> "$T/err" || rc=$?
  [ "$rc" -eq 2 ] || fail "decompress of $3 exited $rc, not 2"
  [ "$(cat "$T/err")" = "$2" ] || fail "decompress of $3 said [$(cat "$T/err")], not [$2]"
  if [ $# -ge 4 ] && [ "$(wc -c < "$T/out")" -gt "$4" ]; then fail "decompress of $3 wrote more than its input's $4 bytes"; fi
}
flip() {  # flip <file> <offset> <out>: <file> with the byte at <offset> changed
  _b="$(dd if="$1" bs=1 skip="$2" count=1 2>/dev/null | od -An -tu1 | tr -d ' ')"
  { head -c "$2" "$1"; printf "\\$(printf %03o $(((_b + 1) % 256)))"; tail -c +"$(($2 + 2))" "$1"; } > "$3"
}

: > "$T/nothing"
refused "$T/nothing" "stevedore: not gzip or bzip2" "empty input"
printf 'pbzx\000\000\000\000\000\020\000\000' > "$T/pbzx"
refused "$T/pbzx" "stevedore: pbzx, not supported" "a pbzx stream"
printf 'hello, world\n' > "$T/text"
refused "$T/text" "stevedore: not gzip or bzip2" "plain text"
printf 'B' > "$T/b"
refused "$T/b" "stevedore: not gzip or bzip2" "one byte of bzip2's magic"

for ext in bz2 gz; do
  [ "$ext" = bz2 ] && FX="$BZ" || FX="$GZ"
  size="$(wc -c < "$FX/toc-text.$ext")"
  full="$(wc -c < "$T/toc-text")"
  { cat "$FX/toc-text.$ext"; printf x; } > "$T/trailing.$ext"
  refused "$T/trailing.$ext" "stevedore: data after the end of the stream" "toc-text.$ext with a byte after it" "$full"
  cat "$FX/toc-text.$ext" "$FX/one-byte.$ext" > "$T/two.$ext"
  refused "$T/two.$ext" "stevedore: data after the end of the stream" "two $ext streams concatenated" "$full"
  head -c "$((size - 10))" "$FX/toc-text.$ext" > "$T/short.$ext"
  refused "$T/short.$ext" "stevedore: corrupt or truncated stream" "toc-text.$ext short by 10 bytes" "$full"
  flip "$FX/toc-text.$ext" "$((size / 2))" "$T/flipped.$ext"
  refused "$T/flipped.$ext" "stevedore: corrupt or truncated stream" "toc-text.$ext with a byte changed mid-stream" "$full"
done

lim=""
if (ulimit -v 131072) 2>/dev/null; then lim="ulimit -v 131072 &&"; fi
rm -f "$T/sd.rc"
n="$( { (eval "$lim" '"$SD" decompress < "$BZ/zeros-256mib.bz2"') 2> "$T/err" || echo $? > "$T/sd.rc"; } | wc -c | tr -d ' ')"
[ ! -f "$T/sd.rc" ] || fail "decompress of 256 MiB of zeros${lim:+ in 128 MiB of address space} exited $(cat "$T/sd.rc"): $(cat "$T/err")"
[ "$n" = 268435456 ] || fail "decompress of 256 MiB of zeros${lim:+ in 128 MiB of address space} wrote $n bytes"

[ "$fails" -eq 0 ] || { echo "decompress-test: $fails failure(s)" >&2; exit 1; }
echo "decompress-test: ok"
