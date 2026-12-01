#!/bin/sh
# platform: macOS-only -- pkgbuild and PlistBuddy build the component pkg
# usage: sh apple-component.sh --root DIR --identifier ID --version V --install-location LOC --out PKG [--scripts DIR]
# platform: Apple’s analyzer supplies bundle metadata; both installation flags must be false to match
#           stevedore’s install-in-place behavior. The caller stamps the input tree at the comparison epoch.
set -eu

ROOT=""; IDENT=""; VER=""; LOC=""; OUT=""; SCRIPTS=""
while [ $# -gt 0 ]; do
  case "$1" in
    --root) ROOT="$2"; shift 2;;
    --identifier) IDENT="$2"; shift 2;;
    --version) VER="$2"; shift 2;;
    --install-location) LOC="$2"; shift 2;;
    --out) OUT="$2"; shift 2;;
    --scripts) SCRIPTS="$2"; shift 2;;
    *) echo "build_component_pkg: unknown arg: $1" >&2; exit 2;;
  esac
done
[ -n "$ROOT" ] && [ -n "$IDENT" ] && [ -n "$VER" ] && [ -n "$LOC" ] && [ -n "$OUT" ] \
  || { echo "build_component_pkg: need --root --identifier --version --install-location --out" >&2; exit 2; }
[ -d "$ROOT" ] || { echo "build_component_pkg: no payload root: $ROOT" >&2; exit 1; }

# platform: --analyze emits a component plist: an array with one dict per BUNDLE in the payload
#           (plain files are not components and never appear). Flip both flags off on every entry,
#           Add-ing the key when --analyze omitted it. PlistBuddy (not python) so this runs on the
#           10.9 dev box AND macOS-26 CI.
plist="$(dirname "$OUT")/$(basename "$OUT" .pkg)-components.plist"
/usr/bin/pkgbuild --analyze --root "$ROOT" "$plist" >&2
i=0
while /usr/libexec/PlistBuddy -c "Print :$i" "$plist" >/dev/null 2>&1; do
  for key in BundleIsRelocatable BundleIsVersionChecked; do
    /usr/libexec/PlistBuddy -c "Set :$i:$key false" "$plist" 2>/dev/null \
      || /usr/libexec/PlistBuddy -c "Add :$i:$key bool false" "$plist"
  done
  i=$((i + 1))
done
echo "build_component_pkg: forced install-in-place on $i bundle component(s)" >&2

set -- --root "$ROOT" --component-plist "$plist" \
       --identifier "$IDENT" --version "$VER" --install-location "$LOC"
[ -n "$SCRIPTS" ] && set -- "$@" --scripts "$SCRIPTS"
/usr/bin/pkgbuild "$@" "$OUT" >&2

echo "$OUT"
