#!/bin/sh
# platform: host-agnostic
set -eu
STEVEDORE_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$STEVEDORE_ROOT/build/lib.sh"
B="$(stevedore_build_dir)"
SD="${STEVEDORE:-$B/stevedore}"
FX="$STEVEDORE_ROOT/tests/fixtures/xar-bzip2"
. "$STEVEDORE_ROOT/tests/fixtures/gz/inputs.sh"
fails=0
fail() { echo "FAIL: $*" >&2; fails=$((fails + 1)); }

[ -x "$SD" ] || { echo "FAIL: no stevedore binary at $SD -- build it with sh build/build.sh, or set STEVEDORE" >&2; exit 1; }

T="$(mktemp -d "${TMPDIR:-/tmp}/xar-bzip2-test.XXXXXX")"
trap 'chmod -R u+rwx "$T" 2>/dev/null; rm -rf "$T"' EXIT

while read -r sum name; do
  [ "$(gz_sha256 "$FX/$name")" = "$sum" ] || fail "tests/fixtures/xar-bzip2/$name is not the fixture tests/fixtures/xar-bzip2/sha256 records"
done < "$FX/sha256"

printf '<?xml version="1.0" encoding="utf-8"?>\n<pkg-info identifier="test.bzip2" version="1" install-location="/">\n <payload installKBytes="1" numberOfFiles="4"/>\n</pkg-info>\n' > "$T/PackageInfo"
awk 'BEGIN { for (i = 0; i < 300; i++) printf "BOMStore entry %d of the bzip2 package\n", i }' > "$T/Bom"
i=0
while [ "$i" -lt 256 ]; do printf "\\$(printf %03o "$i")"; i=$((i + 1)); done > "$T/every-byte"

rc=0; "$SD" expand "$FX/good.pkg" "$T/good" 2> "$T/err" || rc=$?
if [ "$rc" -ne 0 ]; then
  fail "expand of good.pkg exited $rc: $(cat "$T/err")"
else
  cmp -s "$T/good/PackageInfo" "$T/PackageInfo" || fail "good.pkg's bzip2 PackageInfo did not expand to its bytes"
  cmp -s "$T/good/Bom" "$T/Bom" || fail "good.pkg's bzip2 Bom did not expand to its bytes"
  [ -f "$T/good/Scripts/postinstall" ] && [ "$(cat "$T/good/Scripts/postinstall")" = "$(printf '#!/bin/sh\nexit 0')" ] \
    || fail "good.pkg's bzip2 Scripts did not unpack its postinstall"
  [ -x "$T/good/Scripts/postinstall" ] || fail "good.pkg's postinstall did not keep its mode 755"
  mkdir "$T/payload"
  (cd "$T/payload" && { "$SD" decompress < "$T/good/Payload" 2> "$T/derr"; echo $? > "$T/drc"; } | cpio -id --quiet 2>/dev/null) \
    || fail "good.pkg's Payload did not unpack with cpio"
  [ "$(cat "$T/drc")" = 0 ] || fail "decompress of good.pkg's Payload exited $(cat "$T/drc"): $(cat "$T/derr")"
  cmp -s "$T/payload/usr/lib/libexample.dylib" "$T/every-byte" || fail "good.pkg's Payload did not unpack usr/lib/libexample.dylib"
fi
"$SD" toc "$FX/good.pkg" > "$T/toc" 2> "$T/err" || fail "toc of good.pkg exited $?: $(cat "$T/err")"
[ "$(grep -o 'application/x-bzip2' "$T/toc" | wc -l | tr -d ' ')" = 2 ] || fail "toc of good.pkg does not show its two bzip2 entries"

printf '%s\n' '<?xml version="1.0" encoding="utf-8"?>' '<installer-gui-script minSpecVersion="1">' \
  '<choices-outline><line choice="test.bzip2"/></choices-outline>' \
  '<choice id="test.bzip2" visible="false"><pkg-ref id="test.bzip2"/></choice>' \
  '<pkg-ref id="test.bzip2" version="1" onConclusion="none">good.pkg</pkg-ref>' '</installer-gui-script>' > "$T/dist.xml"
rc=0; "$SD" product --distribution "$T/dist.xml" --package "$FX/good.pkg" --mtime 1700000000 --out "$T/product.pkg" 2> "$T/err" || rc=$?
if [ "$rc" -ne 0 ]; then
  fail "product from good.pkg exited $rc: $(cat "$T/err")"
else
  "$SD" toc "$T/product.pkg" > "$T/ptoc"
  [ "$(grep -o 'application/x-bzip2' "$T/ptoc" | wc -l | tr -d ' ')" = 0 ] || fail "product wrote a bzip2 entry, and stevedore writes gzip only"
  [ "$(grep -o 'application/x-gzip' "$T/ptoc" | wc -l | tr -d ' ')" -ge 3 ] \
    || fail "product did not gzip good.pkg's bzip2 Bom and PackageInfo as it gzips any component's"
  "$SD" expand "$T/product.pkg" "$T/pexp" 2> "$T/err" || fail "expand of the product made from good.pkg exited $?: $(cat "$T/err")"
  cmp -s "$T/pexp/good.pkg/PackageInfo" "$T/PackageInfo" && cmp -s "$T/pexp/good.pkg/Bom" "$T/Bom" \
    || fail "the product made from good.pkg does not carry its Bom and PackageInfo"
fi

refused() {  # refused <fixture> <expected message> <expected exit>
  rc=0; "$SD" expand "$FX/$1" "$T/${1%.pkg}" 2> "$T/err" || rc=$?
  [ "$rc" -eq "$3" ] || fail "expand of $1 exited $rc, not $3: $(cat "$T/err")"
  grep -qF "$2" "$T/err" || fail "expand of $1 said [$(cat "$T/err")], not [$2]"
  [ ! -e "$T/${1%.pkg}" ] || fail "expand of $1 left its directory behind"
}
refused oversize.pkg "data larger than its declared size" 2
refused corrupt.pkg "corrupt data in archive" 2
refused bomb.pkg "expands past 64 MiB" 2
refused truncated.pkg "corrupt data in archive" 2
refused trailing.pkg "corrupt data in archive" 2
refused empty.pkg "corrupt data in archive" 2

[ "$fails" -eq 0 ] || { echo "xar-bzip2-test: $fails failure(s)" >&2; exit 1; }
echo "xar-bzip2-test: ok"
