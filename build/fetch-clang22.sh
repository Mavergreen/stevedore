#!/bin/sh
# platform: host-agnostic
# usage: sh build/fetch-clang22.sh
# platform: Uses shipyard's shared installer, including the sibling sdk10-9 product and SDK links.
set -eu
SELF="$(cd "$(dirname "$0")" && pwd)"
. "$SELF/msc.sh"
. "$SELF/lib.sh"
# platform: the shared user cache wires the pinned SDK even for older compiler manifests without SDK requires.
if [ "$(uname -s)" = Linux ]; then
  . "$SHIPYARD_SCRIPTS/mavericks_fetch.sh"
  V="$(tr -d ' \t\n' < "$SELF/../components/clang22/version")"
  sha="$(tr -d ' \t\n' < "$SELF/../components/clang22/sha256")"
  case "$V" in ''|.|..|*[!a-zA-Z0-9._-]*) echo "fetch-clang22: invalid version" >&2; exit 2 ;; esac
  case "$sha" in ''|*[!0-9a-f]*) echo "fetch-clang22: no pinned Linux SHA-256" >&2; exit 1 ;; esac
  [ "${#sha}" -eq 64 ] || { echo "fetch-clang22: no pinned Linux SHA-256" >&2; exit 1; }
  asset="clang22-$V-linux-x86_64.tar.gz"
  cache="${MAVERGREEN_TAR_CACHE:-$HOME/.cache/mavergreen-tars}/clang-22/$V"
  shipyard_fetch_verified "${MAVERGREEN_RELEASES:-https://github.com}/Mavergreen/clang-22/releases/download/$V/$asset" \
    "$sha" "$cache" "$asset" >&2 || exit 1
  MAVERGREEN_CLANG22_CACHE="${MAVERGREEN_CLANG22_CACHE:-$(stevedore_build_root)/clang22}"
  # platform: CMake may install the same version globally while building the first slice.
  CLANG22_INSTALLED="$MAVERGREEN_CLANG22_CACHE/$V/linux"
  export MAVERGREEN_CLANG22_CACHE CLANG22_INSTALLED
fi
CL="$(sh "$SHIPYARD_SCRIPTS/fetch_clang22.sh" "$SELF/../components/clang22")"
if [ "$(uname -s)" = Linux ]; then
  # platform: version-only installed prefixes and mutable release sums cannot override the committed archive.
  # platform: shipyard's stamp is the archive digest, alone or followed by what else the tree depends on (" tag=V").
  stamp="$(sed -n 1p "$CL/.mavergreen-archive-sha256" 2>/dev/null || :)"
  [ "${stamp%% *}" = "$sha" ] \
    || { echo "fetch-clang22: selected compiler is not from the committed archive" >&2; exit 1; }
  case "$stamp" in
    "$sha tag=$V split")
      python3 -I "$SELF/check-compiler.py" "$SHIPYARD_SCRIPTS/product-tar.py" "$cache/$asset" "$CL" >&2 ;;
    *) python3 "$SHIPYARD_SCRIPTS/product-tar.py" "$cache/$asset" clang22 "$stamp" "$CL" >&2 ;;
  esac
fi
printf '%s\n' "$CL"
