#!/bin/sh
# platform: host-agnostic
# usage: sh tests/linux/compiler-pin-test.sh
# spec: INGREDIENTS.md -- a compiler bump must refuse a missing or stale committed Linux archive digest.
set -eu
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/compiler-pin.XXXXXX")"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/repo/build" "$T/repo/components/clang22" "$T/releases/Mavergreen/clang-22/releases/download/1.2.3"
cp "$ROOT/build/fetch-clang22.sh" "$ROOT/build/lib.sh" "$ROOT/build/msc.sh" "$T/repo/build/"
printf '1.2.3\n' > "$T/repo/components/clang22/version"
printf '%064d\n' 0 > "$T/repo/components/clang22/sha256"
printf 'compiler archive\n' > "$T/releases/Mavergreen/clang-22/releases/download/1.2.3/clang22-1.2.3-linux-x86_64.tar.gz"
# platform: a uname shim selects the Linux digest contract even on the Apple oracle host.
mkdir "$T/shim"
printf '#!/bin/sh\ncase "$1" in -s) echo Linux ;; -m) echo x86_64 ;; *) exit 2 ;; esac\n' > "$T/shim/uname"
chmod 755 "$T/shim/uname"
if PATH="$T/shim:$PATH" MAVERGREEN_RELEASES="file://$T/releases" MAVERGREEN_TAR_CACHE="$T/cache" \
  MAVERICKS_BUILD_ROOT="$T/build" SHIPYARD_FETCH_BACKOFF=0 sh "$T/repo/build/fetch-clang22.sh" > "$T/out" 2>&1; then
  echo 'FAIL: accepted a compiler archive with a stale committed digest' >&2; exit 1
fi
grep -q 'not the pinned' "$T/out" || { echo 'FAIL: did not reject the committed compiler digest before using the shared installer' >&2; cat "$T/out" >&2; exit 1; }
# platform: a shared fetcher can select an installed or cached tree by version. Its bytes must still match the pin.
. "$ROOT/build/msc.sh"
mkdir -p "$T/shared" "$T/archive/opt/mavergreen/clang22/bin" "$T/selected/bin"
cp "$SHIPYARD_SCRIPTS/mavericks_fetch.sh" "$SHIPYARD_SCRIPTS/product-tar.py" "$T/shared/"
printf 'compiler A\n' > "$T/archive/opt/mavergreen/clang22/bin/clang"
printf 'compiler B\n' > "$T/selected/bin/clang"
chmod 755 "$T/archive/opt/mavergreen/clang22/bin/clang" "$T/selected/bin/clang"
for tool in ld64.lld llvm-lipo llvm-otool llvm-nm llvm-strings; do
  cp "$T/selected/bin/clang" "$T/selected/bin/$tool"
  cp "$T/archive/opt/mavergreen/clang22/bin/clang" "$T/archive/opt/mavergreen/clang22/bin/$tool"
done
printf '<key>version</key>\n<string>1.2.3</string>\n' > "$T/selected/mavergreen.plist"
cp "$T/selected/mavergreen.plist" "$T/archive/opt/mavergreen/clang22/"
asset="$T/releases/Mavergreen/clang-22/releases/download/1.2.3/clang22-1.2.3-linux-x86_64.tar.gz"
tar -czf "$asset" -C "$T/archive" opt
sha="$(shasum -a 256 "$asset" | cut -c1-64)"
printf '%s\n' "$sha" > "$T/repo/components/clang22/sha256"
printf '%s\n' "$sha" > "$T/selected/.mavergreen-archive-sha256"
printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "$T/selected" > "$T/shared/fetch_clang22.sh"
if PATH="$T/shim:$PATH" SHIPYARD_SCRIPTS="$T/shared" MAVERGREEN_RELEASES="file://$T/releases" \
  MAVERGREEN_TAR_CACHE="$T/other-cache" MAVERICKS_BUILD_ROOT="$T/build" SHIPYARD_FETCH_BACKOFF=0 \
  sh "$T/repo/build/fetch-clang22.sh" > "$T/selected.out" 2>&1; then
  echo 'FAIL: accepted a selected compiler tree whose bytes differ from the committed archive' >&2; exit 1
fi
grep -q 'cached file contents changed' "$T/selected.out" || { cat "$T/selected.out" >&2; exit 1; }

# platform: The shared helper prefers a same-version global install left by CMake.
mv "$T/selected" "$T/global"
rm "$T/global/.mavergreen-archive-sha256"
for f in $(sh "$SHIPYARD_SCRIPTS/script-closure.sh" fetch_clang22.sh); do
  mkdir -p "$T/shared/$(dirname "$f")"; cp "$SHIPYARD_SCRIPTS/$f" "$T/shared/$f"
done
cat > "$T/shared/fetch_product_tar.sh" <<'SH'
#!/bin/sh
set -eu
[ "$1" = clang22 ] && [ "$2" = 1.2.3 ]
mkdir -p "$(dirname "$3")"
python3 "$(dirname "$0")/product-tar.py" "$TEST_ARCHIVE" clang22 "$TEST_SHA" "$3"
SH
PATH="$T/shim:$PATH" SHIPYARD_SCRIPTS="$T/shared" MAVERGREEN_RELEASES="file://$T/releases" \
  MAVERGREEN_TAR_CACHE="$T/other-cache" MAVERICKS_BUILD_ROOT="$T/build" SHIPYARD_FETCH_BACKOFF=0 \
  MAVERGREEN_CLANG22_CACHE="$T/pinned" CLANG22_INSTALLED="$T/global" \
  TEST_ARCHIVE="$asset" TEST_SHA="$sha" sh "$T/repo/build/fetch-clang22.sh" > "$T/global.out"
[ "$(cat "$T/global.out")" = "$T/pinned/1.2.3/linux" ]
[ "$(cat "$T/global/bin/clang")" = 'compiler B' ]

# spec: Shipyard tests/clang22-links-test.sh -- only the selected sibling target is valid.
group="$T/archive/opt/mavergreen"
mkdir -p "$group/llvm22/x86_64-unknown-linux-gnu/bin"
tool="$group/llvm22/x86_64-unknown-linux-gnu/bin/FileCheck"
cp "$group/clang22/bin/clang" "$tool"
link="$group/clang22/bin/FileCheck"
ln -s ../../llvm22/x86_64-unknown-linux-gnu/bin/FileCheck "$link"
COPYFILE_DISABLE=1 tar -czf "$asset" -C "$T/archive" opt/mavergreen/clang22
cp "$ROOT/build/check-compiler.py" "$T/repo/build/"
sha="$(shasum -a 256 "$asset" | awk '{print $1}')"
echo "$sha" > "$T/repo/components/clang22/sha256"
echo "$sha tag=1.2.3 split" > "$group/clang22/.mavergreen-archive-sha256"
printf '#!/bin/sh\nprintf "%%s\\n" "%s"\n' "$group/clang22" > "$T/shared/fetch_clang22.sh"
split_check() {
  PATH="$T/shim:$PATH" SHIPYARD_SCRIPTS="$T/shared" MAVERGREEN_RELEASES="file://$T/releases" \
    MAVERGREEN_TAR_CACHE="$T/split-cache" MAVERICKS_BUILD_ROOT="$T/build" SHIPYARD_FETCH_BACKOFF=0 \
    sh "$T/repo/build/fetch-clang22.sh"
}
split_check
echo changed > "$group/clang22/bin/clang"
if split_check 2>/dev/null; then echo "FAIL changed split compiler"; exit 1; fi
cp "$tool" "$group/clang22/bin/clang"
mv "$tool" "$T/other"
ln -s "$T/other" "$tool"
if split_check 2>/dev/null; then echo "FAIL link outside LLVM"; exit 1; fi
echo 'compiler-pin-test: ok'
