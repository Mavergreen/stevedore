#!/bin/sh
# platform: host-agnostic
#   usage: sh tests/fixtures/bz/generate.sh
#          Rewrites the .bz2 fixtures here, and their sha256 list, with the host's bzip2 -9 (needed only
#          here: stevedore never writes bzip2, and the tests that read these need no bzip2). The inputs are
#          tests/fixtures/gz/inputs.sh's, and zeros-256mib.bz2 holds 268435456 zero bytes. Regenerate
#          them only on purpose, and say so in the commit.
set -eu
FX="$(cd "$(dirname "$0")" && pwd)"
GZ="$(dirname "$FX")/gz"
command -v bzip2 > /dev/null 2>&1 || { echo "generate: needs the host's bzip2" >&2; exit 2; }
. "$GZ/inputs.sh"
T="$(mktemp -d "${TMPDIR:-/tmp}/bz-generate.XXXXXX")"
trap 'rm -rf "$T"' EXIT
gz_inputs "$GZ" "$T"
for name in empty one-byte random-1mib toc-text; do bzip2 -9 < "$T/$name" > "$FX/$name.bz2"; done
head -c 268435456 /dev/zero | bzip2 -9 > "$FX/zeros-256mib.bz2"
: > "$FX/sha256"
for name in empty one-byte random-1mib toc-text zeros-256mib; do
  printf '%s %s.bz2\n' "$(gz_sha256 "$FX/$name.bz2")" "$name" >> "$FX/sha256"
done
