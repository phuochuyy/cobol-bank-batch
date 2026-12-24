#!/usr/bin/env bash
# Print the directory of Oracle Instant Client (sqlplus, sqlldr and the Pro*COBOL
# precompiler procob), downloading it the first time. make sql builds the embedded
# SQL programs with it, and CI runs the database tests against an Oracle container
# with it: put the directory in PATH and LD_LIBRARY_PATH.
#
# Version 19 like the 19c database of the real run (a 19 client also connects
# to 23ai). The checksums are the ones Oracle publishes on the download page:
# a changed download is never run. Every package must have the same version.
# Needs unzip (the zips hold symlinks) and libaio.so.1. Debian trixie (libaio1t64)
# names it libaio.so.1t64, so the directory gets a link with the old name.
set -euo pipefail
VERSION=19.33.0.0.0dbru
BASE=https://download.oracle.com/otn_software/linux/instantclient/1933000
declare -A SHA256=(
  [basiclite]=b431fa630fa6c6a8a074a7d241081a773ef94b7192686168c2a1bfd77c64e203
  [sqlplus]=050d5089dc1529abe942195c86ea177551c539066562480d7b2d12e1a6576b6f
  [precomp]=20f4116ce7a72cd2f00caca62087923a4fc78fdc10c4b50c85ac2847f5865471
  [tools]=8c7509c4eee883f492caf2bebddbdf02584fc0c5c41159dd218e98ae50d7b32b
)

TOOLS="$(cd "$(dirname "$0")/.." && pwd)/.tools"
DIR="$TOOLS/instantclient_19_33"

if [[ ! -x $DIR/sqlldr || ! -x $DIR/sdk/procob ]]; then
  mkdir -p "$TOOLS"
  for package in basiclite sqlplus tools precomp; do
    zip="$TOOLS/instantclient-$package-linux.x64-$VERSION.zip"
    echo "downloading Instant Client $package $VERSION" >&2
    curl -fsSL --retry 3 -o "$zip" "$BASE/$(basename "$zip")"
    echo "${SHA256[$package]}  $zip" | sha256sum --check --quiet >&2
    unzip -qo "$zip" -d "$TOOLS"
  done
fi
renamed=/usr/lib/x86_64-linux-gnu/libaio.so.1t64
if [[ -e $renamed && ! -e /usr/lib/x86_64-linux-gnu/libaio.so.1 ]]; then ln -sf "$renamed" "$DIR/libaio.so.1"; fi
echo "$DIR"
