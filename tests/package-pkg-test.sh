#!/bin/sh
# platform: host-agnostic
#   usage: sh tests/package-pkg-test.sh
#          The release is packaged by the pinned stevedore, not by pkgbuild or productbuild: package-pkg.sh
#          calls no tool but stevedore's component and product for the pkg; components/stevedore pins a
#          release and the digest of its pkg; fetch-stevedore.sh unpacks the binary of a release it can verify
#          against that digest, and refuses any other. Against a synthetic release served from a file:// tree,
#          package-pkg.sh then writes a pkg whose Distribution holds the install floor, the base first and
#          the stevedore component, whose payload holds the binary and the updater, which matches what pkgbuild
#          and productbuild write from the same staged roots (build/oracle-pkg.sh), and which is the same pkg,
#          byte for byte, when packaged again two seconds later, and, where git runs, when packaged with no
#          SOURCE_DATE_EPOCH from a commit made at that time. It packages with a copy of shipyard's scripts and
#          updater templates, and with a stand-in MavericksShipyardConfigVersion.cmake when SHIPYARD_SCRIPTS has none
#          beside it (the action's own checkout on a Linux runner, copied into the 10.9 guest), so it needs no git.
set -eu
STEVEDORE_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
. "$STEVEDORE_ROOT/build/lib.sh"
B="$(stevedore_build_dir)"
SD="${STEVEDORE:-$B/stevedore}"
SHIPYARD_SCRIPTS="${SHIPYARD_SCRIPTS:-/usr/local/mavergreen/shipyard/share/cmake/MavericksShipyard/scripts}"
export SHIPYARD_SCRIPTS
fail() { echo "FAIL: $*" >&2; exit 1; }
P="$STEVEDORE_ROOT/build/package-pkg.sh"

runs() { "$@" >/dev/null 2>&1; }
ORACLE=""
[ "$(uname -s)" != Darwin ] || ORACLE=1
[ -f "$SHIPYARD_SCRIPTS/../updater/updatecheck.plist.in" ] || { echo "package-pkg-test: SKIP (no shipyard updater templates beside $SHIPYARD_SCRIPTS)"; exit 77; }
[ -x "$SD" ] || fail "no stevedore binary at $SD -- build it with sh build/build.sh, or set STEVEDORE"

if sed 's/^[[:space:]]*#.*//' "$P" | grep -Eq 'pkgbuild|productbuild|build_component_pkg|set_install_floor'; then
  fail "build/package-pkg.sh calls a tool other than stevedore to write the pkg"
fi
sed 's/^[[:space:]]*#.*//' "$P" | grep -q '"\$PACKAGER" component ' || fail "build/package-pkg.sh does not write the component with the packager"
sed 's/^[[:space:]]*#.*//' "$P" | grep -q '"\$PACKAGER" product ' || fail "build/package-pkg.sh does not write the product with the packager"

V="$(tr -d ' \t\n' < "$STEVEDORE_ROOT/components/stevedore/version")"
sha="$(tr -d ' \t\n' < "$STEVEDORE_ROOT/components/stevedore/sha256")"
case "$V" in ''|*[!0-9.]*) fail "components/stevedore/version holds '$V', not a YYYYMMDD.N release" ;; esac
[ "${#sha}" -eq 64 ] && case "$sha" in *[!0-9a-f]*) false ;; esac || fail "components/stevedore/sha256 holds no SHA-256"

T="$(mktemp -d "${TMPDIR:-/tmp}/package-pkg.XXXXXX")"
trap 'chmod -R u+rwx "$T" 2>/dev/null; rm -rf "$T"' EXIT
FAKEV=20990101.7
SY="$T/shipyard"
mkdir "$SY"
cp -R "$SHIPYARD_SCRIPTS" "$SY/scripts"
cp -R "$SHIPYARD_SCRIPTS/../updater" "$SY/updater"
if [ -f "$SHIPYARD_SCRIPTS/../MavericksShipyardConfigVersion.cmake" ]; then
  cp "$SHIPYARD_SCRIPTS/../MavericksShipyardConfigVersion.cmake" "$SY/"
else
  printf 'set(PACKAGE_VERSION "1.0.0")\n' > "$SY/MavericksShipyardConfigVersion.cmake"
fi
SHIPYARD_SCRIPTS="$SY/scripts"

mkdir -p "$T/rel/Mavergreen/stevedore/releases/download/$FAKEV" "$T/pl/usr/local/mavergreen/stevedore/bin" "$T/pkgs" "$T/scripts"
printf '#!/bin/sh\necho "stevedore %s"\n' "$FAKEV" > "$T/pl/usr/local/mavergreen/stevedore/bin/stevedore"
chmod 755 "$T/pl/usr/local/mavergreen/stevedore/bin/stevedore"
"$SD" component --root "$T/pl" --identifier dev.mavergreen.stevedore --version "$FAKEV" --install-location / \
  --mtime 1672574400 --out "$T/pkgs/stevedore.pkg"
printf '<?xml version="1.0" encoding="utf-8"?>\n<installer-gui-script minSpecVersion="1">\n<choices-outline><line choice="default"><line choice="dev.mavergreen.stevedore"/></line></choices-outline>\n<choice id="default"/>\n<choice id="dev.mavergreen.stevedore"><pkg-ref id="dev.mavergreen.stevedore"/></choice>\n<pkg-ref id="dev.mavergreen.stevedore" version="0">stevedore.pkg</pkg-ref>\n</installer-gui-script>\n' > "$T/dist.xml"
REL="$T/rel/Mavergreen/stevedore/releases/download/$FAKEV"
"$SD" product --distribution "$T/dist.xml" --package "$T/pkgs/stevedore.pkg" --mtime 1672574400 --out "$REL/stevedore-$FAKEV.pkg"
if [ "$(uname -s)" = Linux ]; then
  mkdir -p "$T/tar/opt/mavergreen/stevedore/bin"
  cp "$T/pl/usr/local/mavergreen/stevedore/bin/stevedore" "$T/tar/opt/mavergreen/stevedore/bin/"
  tar -czf "$REL/stevedore-$FAKEV-linux-x86_64.tar.gz" -C "$T/tar" opt
  good="$(sha256sum "$REL/stevedore-$FAKEV-linux-x86_64.tar.gz" | cut -c1-64)"
else
  good="$(shasum -a 256 "$REL/stevedore-$FAKEV.pkg" | cut -c1-64)"
fi

repo() {  # repo DIR DIGEST -- a copy of the build scripts and pins, pinned to the synthetic release
  mkdir -p "$1/components/stevedore"
  cp -R "$STEVEDORE_ROOT/build" "$1/build"
  printf '%s\n' "$FAKEV" > "$1/components/stevedore/version"
  printf '%s\n' "$2" > "$1/components/stevedore/sha256"
  printf '%s\n' "$2" > "$1/components/stevedore/linux-sha256"
}
fetch() {  # fetch DIR CACHE -- fetch-stevedore.sh of the copy in DIR, against the synthetic release
  MAVERGREEN_RELEASES="file://$T/rel" MAVERGREEN_PKG_CACHE="$2" MAVERICKS_BUILD_ROOT="$T/build-root" SHIPYARD_FETCH_BACKOFF=0 \
    sh "$1/build/fetch-stevedore.sh"
}

repo "$T/bad" "$(printf 0%.0s $(seq 1 64))"
if fetch "$T/bad" "$T/bad-cache" > "$T/bad.out" 2>&1; then fail "fetch-stevedore.sh accepted a pkg that is not the pinned digest"; fi
grep -Eq 'not the pinned|[Cc]hecksum|SHA-256|sha256' "$T/bad.out" || fail "fetch-stevedore.sh refused the wrong digest without saying so: $(tr '\n' '|' < "$T/bad.out")"
[ ! -e "$T/build-root/stevedore-packager" ] || [ -z "$(ls "$T/build-root/stevedore-packager" 2>/dev/null)" ] \
  || fail "fetch-stevedore.sh left an unverified binary behind"

mkdir "$T/nopin" && repo "$T/nopin" "" && rm "$T/nopin/components/stevedore/sha256" "$T/nopin/components/stevedore/linux-sha256"
if fetch "$T/nopin" "$T/nopin-cache" > "$T/nopin.out" 2>&1; then fail "fetch-stevedore.sh ran with no pinned digest"; fi
grep -q 'pin-stevedore.sh' "$T/nopin.out" || fail "fetch-stevedore.sh with no digest does not name pin-stevedore.sh: $(tr '\n' '|' < "$T/nopin.out")"

repo "$T/good" "$good"
prefix="$(fetch "$T/good" "$T/good-cache")" || fail "fetch-stevedore.sh refused the pinned release"
[ "$("$prefix/bin/stevedore" --version)" = "stevedore $FAKEV" ] || fail "the fetched binary is not the pinned release's"
[ "$(fetch "$T/good" "$T/good-cache")" = "$prefix" ] || fail "a second fetch-stevedore.sh did not reuse the first's prefix"

mkdir -p "$T/lipo" "$T/app/stevedore-updater.app/Contents/MacOS"
printf '#!/bin/sh\necho "arm64 x86_64"\n' > "$T/lipo/lipo"
chmod 755 "$T/lipo/lipo"
printf '#!/bin/sh\necho "stevedore 20990102.1"\n' > "$T/stevedore"
chmod 755 "$T/stevedore"
: > "$T/app/stevedore-updater.app/Contents/MacOS/stevedore-updater"
chmod 755 "$T/app/stevedore-updater.app/Contents/MacOS/stevedore-updater"
cat > "$T/app/stevedore-updater.app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$(sh "$SHIPYARD_SCRIPTS/product-name.sh" updater-bundle-id stevedore)</string>
<key>SUFeedURL</key><string>$(sh "$SHIPYARD_SCRIPTS/product-name.sh" feed stevedore)</string>
<key>CFBundleShortVersionString</key><string>20990102.1</string>
<key>CFBundleVersion</key><string>20990102.1</string>
<key>CFBundleExecutable</key><string>stevedore-updater</string>
<key>CFBundlePackageType</key><string>APPL</string>
</dict></plist>
PLIST

mkdir "$T/work"
cp -R "$STEVEDORE_ROOT/build" "$T/work/build"
printf '20990102.1\n' > "$T/work/VERSION"
mkdir -p "$T/work/components" "$T/work/tests/fixtures"
cp -R "$STEVEDORE_ROOT/tests/fixtures/oracle" "$T/work/tests/fixtures/oracle"
cp -R "$STEVEDORE_ROOT/components/zlib" "$STEVEDORE_ROOT/components/clang22" "$STEVEDORE_ROOT/components/stevedore" "$T/work/components/"
pkg() {  # pkg DIR [VAR=VALUE...] -- package-pkg.sh of the copy in DIR with the synthetic inputs, packaged by $SD
  ( cd "$1" && shift && unset SOURCE_DATE_EPOCH \
      && env LIPO="$T/lipo/lipo" STEVEDORE_PACKAGER="$SD" STEVEDORE_ORACLE="$ORACLE" MAVERICKS_BUILD_ROOT="$T/build-root" "$@" \
      sh build/package-pkg.sh "$T/stevedore" "$T/app/stevedore-updater.app" )
}
pkg "$T/work" SOURCE_DATE_EPOCH=1672574400 > "$T/pkg.out" 2> "$T/pkg.err" || fail "package-pkg.sh failed: $(tail -5 "$T/pkg.err" | tr '\n' '|')"
out="$T/work/dist/stevedore-20990102.1.pkg"
[ "$(cat "$T/pkg.out")" = dist/stevedore-20990102.1.pkg ] && [ -f "$out" ] || fail "package-pkg.sh printed '$(cat "$T/pkg.out")' and wrote no $out"
"$SD" expand "$out" "$T/x" || fail "pkgutil cannot expand the pkg"
grep -q 'os-version min="10.9.5"' "$T/x/Distribution" || fail "the Distribution holds no 10.9.5 floor"
grep -q 'hostArchitectures="x86_64,arm64"' "$T/x/Distribution" || fail "the Distribution does not take both architectures"
[ "$(sed -n 's/.*<line choice="\([^"]*\)".*/\1/p' "$T/x/Distribution" | grep -v '^default$' | sed -n 1p)" = dev.mavergreen.base ] \
  || fail "the base is not first in the Distribution"
[ -d "$T/x/stevedore.pkg" ] && [ -d "$T/x/mavergreen-base.pkg" ] || fail "the product holds $(ls "$T/x" | tr '\n' ' '), not stevedore.pkg and mavergreen-base.pkg"
grep -q 'identifier="dev.mavergreen.stevedore"' "$T/x/stevedore.pkg/PackageInfo" || fail "the component's identifier is not dev.mavergreen.stevedore"
grep -q 'version="20990102.1"' "$T/x/stevedore.pkg/PackageInfo" || fail "the component's version is not 20990102.1"
mkdir -p "$T/xf/stevedore.pkg/Payload"
(cd "$T/xf/stevedore.pkg/Payload" && gzip -dc "$T/x/stevedore.pkg/Payload" | cpio -id --quiet) || fail "cannot unpack the payload"
[ "$("$T/xf/stevedore.pkg/Payload/usr/local/mavergreen/stevedore/bin/stevedore" --version)" = "stevedore 20990102.1" ] \
  || fail "the payload does not hold the binary"
[ -d "$T/xf/stevedore.pkg/Payload/Library/Application Support/Mavergreen/stevedore-updater.app" ] || fail "the payload does not hold the updater"
[ "$("$SD" plist get "$T/xf/stevedore.pkg/Payload/usr/local/mavergreen/stevedore/mavergreen.plist" :slim-host:0)" = bin/stevedore ] \
  || fail "the manifest does not declare the host executable for slimming"
[ -f "$T/x/stevedore.pkg/Scripts/postinstall" ] || fail "the component carries no postinstall"
cp "$out" "$T/first.pkg"
sleep 2
pkg "$T/work" SOURCE_DATE_EPOCH=1672574400 >/dev/null 2>&1 || fail "the second package-pkg.sh failed"
cmp -s "$T/first.pkg" "$out" || fail "the same commit packaged two seconds apart gave different pkgs"
grep -q 'stevedore-packager=' "$T/work/dist/build-info.txt" || fail "build-info.txt does not record the packager"
grep -qx 'mtime=1672574400' "$T/work/dist/build-info.txt" || fail "build-info.txt does not record the pkg time"
if runs git --version; then
  mkdir "$T/git"
  cp -R "$T/work/." "$T/git/"
  rm -rf "$T/git/dist"
  ( cd "$T/git" && git init -q && git add -A \
      && GIT_AUTHOR_DATE='1672574400 +0000' GIT_COMMITTER_DATE='1672574400 +0000' \
         git -c user.name=t -c user.email=t@example.invalid -c commit.gpgsign=false commit -qm t ) >/dev/null 2>&1 \
    || fail "cannot commit the git fallback's copy"
  pkg "$T/git" STEVEDORE_ORACLE= > /dev/null 2> "$T/git.err" || fail "package-pkg.sh without SOURCE_DATE_EPOCH failed: $(tail -3 "$T/git.err" | tr '\n' '|')"
  cmp -s "$T/first.pkg" "$T/git/dist/stevedore-20990102.1.pkg" || fail "package-pkg.sh without SOURCE_DATE_EPOCH did not take the commit's time"
else
  echo "package-pkg-test: git does not run here, so the commit-time fallback is not checked" >&2
fi
if [ -n "$ORACLE" ]; then
mkdir "$T/drift"
cp -R "$T/work/." "$T/drift/"
rm -rf "$T/drift/dist"
sed '/manpaths"$/d' "$T/work/build/package-pkg.sh" > "$T/drift/build/package-pkg.sh"
cmp -s "$T/work/build/package-pkg.sh" "$T/drift/build/package-pkg.sh" && fail "the drift mutant changed nothing"
if pkg "$T/drift" SOURCE_DATE_EPOCH=1672574400 > "$T/drift.out" 2> "$T/drift.err"; then fail "package-pkg.sh passed the oracle with a base component that lacks a file shipyard's has"; fi
grep -q 'oracle-pkg: .* is not what pkgbuild and productbuild write' "$T/drift.err" || fail "the drifted base was refused for another reason: $(tail -3 "$T/drift.err" | tr '\n' '|')"
fi
echo "package-pkg-test: ok"
