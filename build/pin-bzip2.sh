#!/bin/sh
# platform: host-agnostic
#   usage: sh build/pin-bzip2.sh [values | apply VERSION SHA256 | fill BASE_REF]
#          Pins the SHA-256 of bzip2-<version>.tar.gz for the release components/bzip2/version names. values
#          downloads the tarball from sourceware.org and Debian's bzip2_<version>.orig.tar.gz (the same
#          bytes, repackaged by name only) and prints "VERSION SHA256" once both hash the same, since bzip2's
#          .sig needs gpg, which 10.9 lacks; apply writes SHA256 into components/bzip2/sha256 when VERSION is
#          the checkout's; fill prints values only when components/bzip2/version moved since BASE_REF and the
#          committed digest is not already that release's. With no argument it runs values, then apply.
set -eu
SELF="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$SELF")"
ver="$(tr -d ' \t\n' < "$ROOT/components/bzip2/version")"
case "$ver" in ''|.|..|*[!a-zA-Z0-9._-]*) echo "pin-bzip2: components/bzip2/version holds '$ver', not a release" >&2; exit 2 ;; esac
pin="$ROOT/components/bzip2/sha256"
valid_sha() { case "$1" in ''|*[!0-9a-f]*) return 1 ;; esac; [ "${#1}" -eq 64 ]; }
sha256() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum < "$1" | cut -c1-64
  else openssl dgst -sha256 < "$1" | awk '{ print $NF }'
  fi
}
values() {
  . "$SELF/msc.sh"
  . "$SHIPYARD_SCRIPTS/mavericks_fetch.sh"
  tmp="$(mktemp -d "${TMPDIR:-/tmp}/pin-bzip2.XXXXXX")"
  trap 'rm -rf "$tmp"' EXIT
  shipyard_curl "https://sourceware.org/pub/bzip2/bzip2-$ver.tar.gz" "$tmp/sourceware.tar.gz"
  shipyard_curl "https://deb.debian.org/debian/pool/main/b/bzip2/bzip2_$ver.orig.tar.gz" "$tmp/debian.tar.gz" || {
    echo "pin-bzip2: Debian does not serve bzip2_$ver.orig.tar.gz, so there is no second source to check sourceware's against" >&2
    exit 1
  }
  a="$(sha256 "$tmp/sourceware.tar.gz")"
  b="$(sha256 "$tmp/debian.tar.gz")"
  [ "$a" = "$b" ] || { echo "pin-bzip2: sourceware's bzip2-$ver.tar.gz is $a but Debian's orig is $b" >&2; exit 1; }
  printf '%s %s\n' "$ver" "$a"
}
apply() {
  [ "$1" = "$ver" ] || { echo "pin-bzip2: $1 is not the release components/bzip2/version names ($ver)" >&2; exit 2; }
  valid_sha "$2" || { echo "pin-bzip2: '$2' is not a SHA-256" >&2; exit 2; }
  printf '%s\n' "$2" > "$pin"
  echo "pin-bzip2: components/bzip2/sha256 = $2 (bzip2 $ver)" >&2
}
case "${1:-}" in
  '') [ $# -le 1 ] || exit 2; out="$(values)"; apply "${out%% *}" "${out#* }" ;;
  values) [ $# -eq 1 ] || exit 2; values ;;
  apply) [ $# -eq 3 ] || { echo 'usage: pin-bzip2.sh apply VERSION SHA256' >&2; exit 2; }; apply "$2" "$3" ;;
  fill)
    [ $# -eq 2 ] || { echo 'usage: pin-bzip2.sh fill BASE_REF' >&2; exit 2; }
    base_rev="$(git -C "$ROOT" merge-base "$2" HEAD)"
    [ -n "$(git -C "$ROOT" diff "$base_rev" HEAD -- components/bzip2/version)" ] || exit 0
    out="$(values)"
    [ ! -f "$pin" ] || [ "$(cat "$pin")" != "${out#* }" ] || exit 0
    printf '%s\n' "$out" ;;
  *) echo 'usage: pin-bzip2.sh [values | apply VERSION SHA256 | fill BASE_REF]' >&2; exit 2 ;;
esac
