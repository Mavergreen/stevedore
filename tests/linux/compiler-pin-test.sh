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
echo 'compiler-pin-test: ok'
