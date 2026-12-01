#!/bin/sh
# platform: macOS-only -- pkgbuild, productbuild, pkgutil and xar write and read the pkgs it compares
#   usage: sh build/oracle-pkg.sh WORK PKG MTIME VERSION
#          WORK holds the Linux package's staged root, scripts and distribution.xml. Stamp both Apple
#          components at MTIME, stage the base independently from shipyard's helper/template, and compare
#          Apple's product with PKG. No shipyard packaging wrapper supplies the oracle.
set -eu
SELF="$(cd "$(dirname "$0")" && pwd)"
STEVEDORE_ROOT="$(dirname "$SELF")"
. "$SELF/msc.sh"
[ $# -eq 4 ] || { echo "usage: sh build/oracle-pkg.sh WORK PKG MTIME VERSION" >&2; exit 2; }
WORK="$1"; PKG="$2"; MT="$3"; VER="$4"
FX="$STEVEDORE_ROOT/tests/fixtures"
. "$FX/oracle/normalize.sh"
. "$FX/oracle/compare.sh"
T="$(mktemp -d "${TMPDIR:-/tmp}/oracle-pkg.XXXXXX")"
trap 'chmod -R u+rwx "$T" 2>/dev/null; rm -rf "$T"' EXIT
fails=0
fail() { echo "FAIL: $*" >&2; fails=$((fails + 1)); }
stamp="$(date -u -r "$MT" +%Y%m%d%H%M.%S)"
find "$WORK/root" "$WORK/scripts" -exec env TZ=UTC touch -h -t "$stamp" {} +
mkdir "$T/pkgs"
# platform: Independently stage the base using shipyard's public helper/template, then let Apple write it.
# platform: Do not call build-base-component.sh or build_component_pkg.sh: both now invoke stevedore.
if [ -f "$SHIPYARD_SCRIPTS/../MavericksShipyardConfigVersion.cmake" ]; then
  BV="$(sed -n 's/.*set(PACKAGE_VERSION "\([^"]*\)").*/\1/p' "$SHIPYARD_SCRIPTS/../MavericksShipyardConfigVersion.cmake" | head -1)"
else
  BV="${SHIPYARD_VERSION:?oracle-pkg: SHIPYARD_VERSION required}"
fi
BR="$T/base/root/usr/local/mavergreen/.base/$BV"
mkdir -p "$BR" "$T/base/scripts"
sed -e "s/@MAVERGREEN_VERSION@/$BV/" -e '/^\. "\$(dirname "\$0")\/lib\/host-arch\.sh"$/{' \
  -e "r $SHIPYARD_SCRIPTS/lib/host-arch.sh" -e d -e '}' "$SHIPYARD_SCRIPTS/mavergreen.sh" > "$BR/mavergreen"
chmod 755 "$BR/mavergreen"
printf '/usr/local/mavergreen/bin\n/usr/local/mavergreen/sbin\n' > "$BR/paths"
printf '/usr/local/mavergreen/share/man\n' > "$BR/manpaths"
sh "$SHIPYARD_SCRIPTS/build-base-component.sh" --emit-postinstall "$T/base/scripts/postinstall" --version "$BV"
find "$T/base" -exec env TZ=UTC touch -h -t "$stamp" {} +
sh "$FX/oracle/apple-component.sh" --root "$T/base/root" --identifier dev.mavergreen.base --version "$BV" \
  --install-location / --scripts "$T/base/scripts" --out "$T/pkgs/mavergreen-base.pkg" >/dev/null
sh "$FX/oracle/apple-component.sh" --root "$WORK/root" --identifier dev.mavergreen.stevedore --version "$VER" \
  --install-location / --scripts "$WORK/scripts" --out "$T/pkgs/stevedore.pkg" >/dev/null
/usr/bin/productbuild --distribution "$WORK/distribution.xml" --package-path "$T/pkgs" "$T/pb.pkg" >/dev/null
SAME_COMPONENTS=1 same_products "the release pkg" "$T/pb.pkg" "$PKG" || :
[ "$fails" -eq 0 ] || { echo "oracle-pkg: $PKG is not what pkgbuild and productbuild write from the same inputs ($fails difference(s))" >&2; exit 1; }
echo "oracle-pkg: $PKG matches pkgbuild and productbuild" >&2
