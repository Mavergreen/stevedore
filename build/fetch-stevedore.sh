#!/bin/sh
# platform: host-agnostic
#   usage: sh build/fetch-stevedore.sh
#          Prints the prefix whose bin/stevedore is the stevedore release components/stevedore/version names,
#          the packager build/package-pkg.sh packages with. On Darwin its universal pkg is fetched once into
#          ${MAVERGREEN_PKG_CACHE:-$HOME/Library/Caches/mavergreen-pkgs}/stevedore, verified against
#          components/stevedore/sha256 (build/pin-stevedore.sh writes it), and its binary is unpacked once
#          into the build root and run to check its version. Linux uses its archive and linux-sha256. MAVERGREEN_RELEASES replaces https://github.com.
set -eu
SELF="$(cd "$(dirname "$0")" && pwd)"
STEVEDORE_ROOT="$(dirname "$SELF")"
. "$SELF/lib.sh"
. "$SELF/msc.sh"
. "$SHIPYARD_SCRIPTS/mavericks_fetch.sh"
V="$(tr -d ' \t\n' < "$STEVEDORE_ROOT/components/stevedore/version")"
case "$V" in ''|.|..|*[!a-zA-Z0-9._-]*) echo "fetch-stevedore: components/stevedore/version holds '$V', not a release tag" >&2; exit 2 ;; esac
host="$(uname -s)"
case "$host" in Linux) pin=linux-sha256 ;; Darwin) pin=sha256 ;; *) exit 2 ;; esac
sha=""
[ ! -f "$STEVEDORE_ROOT/components/stevedore/$pin" ] || sha="$(tr -d ' \t\n' < "$STEVEDORE_ROOT/components/stevedore/$pin")"
case "$sha" in ''|*[!0-9a-f]*) echo "fetch-stevedore: components/stevedore/sha256 holds no SHA-256 for stevedore $V's pkg -- write it with sh build/pin-stevedore.sh" >&2; exit 1 ;; esac
[ "${#sha}" -eq 64 ] || { echo "fetch-stevedore: components/stevedore/sha256 holds no SHA-256 for stevedore $V's pkg -- write it with sh build/pin-stevedore.sh" >&2; exit 1; }
W="$(stevedore_build_root)/stevedore-packager/$V-$sha"
if [ -x "$W/bin/stevedore" ] && [ "$("$W/bin/stevedore" --version 2>/dev/null || :)" = "stevedore $V" ]; then
  printf '%s\n' "$W"; exit 0
fi
if [ "$host" = Linux ]; then
  [ "$(uname -m)" = x86_64 ] || { echo "fetch-stevedore: Linux packager requires x86_64" >&2; exit 2; }
  W="$(stevedore_build_root)/stevedore-packager/linux-$V-$sha"
  asset="stevedore-$V-linux-x86_64.tar.gz"
  url="${MAVERGREEN_RELEASES:-https://github.com}/Mavergreen/stevedore/releases/download/$V/$asset"
  cache="${MAVERGREEN_PKG_CACHE:-$HOME/.cache/mavergreen-pkgs}/stevedore/$V"
  shipyard_fetch_verified "$url" "$sha" "$cache" "$asset" >&2 || exit 1
  mkdir -p "$(dirname "$W")"
  python3 "$SHIPYARD_SCRIPTS/product-tar.py" "$cache/$asset" stevedore "$sha" "$W" >&2
  [ "$("$W/bin/stevedore" --version)" = "stevedore $V" ] || { echo "fetch-stevedore: wrong packager version" >&2; exit 1; }
  printf '%s\n' "$W"; exit 0
fi
asset="stevedore-$V.pkg"
url="${MAVERGREEN_RELEASES:-https://github.com}/Mavergreen/stevedore/releases/download/$V/$asset"
cache="${MAVERGREEN_PKG_CACHE:-$HOME/Library/Caches/mavergreen-pkgs}/stevedore/$V"
shipyard_fetch_verified "$url" "$sha" "$cache" "$asset" >&2 \
  || { echo "fetch-stevedore: could not fetch and verify $url against components/stevedore/sha256" >&2; exit 1; }
mkdir -p "$(dirname "$W")"
x="$(mktemp -d "$(dirname "$W")/.fetch.XXXXXX")"
trap 'rm -rf "$x"' EXIT
# platform: guarded macOS-only call -- the Linux branch exits above
pkgutil --expand "$cache/$asset" "$x/pkg" >&2 || { echo "fetch-stevedore: could not expand $cache/$asset" >&2; exit 1; }
mkdir "$x/payload"
for payload in "$x/pkg/Payload" "$x"/pkg/*/Payload; do
  [ -f "$payload" ] || continue
  (cd "$x/payload" && gzip -dc "$payload" | cpio -id --quiet './usr/local/mavergreen/stevedore/bin/stevedore') || exit 1
done
found="$x/payload/usr/local/mavergreen/stevedore/bin/stevedore"
[ -f "$found" ] || { echo "fetch-stevedore: $asset has no stevedore binary" >&2; exit 1; }
mkdir -p "$x/out/bin"
cp "$found" "$x/out/bin/stevedore"
chmod 755 "$x/out/bin/stevedore"
got="$("$x/out/bin/stevedore" --version 2>/dev/null || :)"
[ "$got" = "stevedore $V" ] || { echo "fetch-stevedore: $asset's stevedore says '$got', not 'stevedore $V'" >&2; exit 1; }
rm -rf "$W"
mv "$x/out" "$W"
printf '%s\n' "$W"
