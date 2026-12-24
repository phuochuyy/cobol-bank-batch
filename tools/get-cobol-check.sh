#!/usr/bin/env bash
# Print the path of the COBOL Check jar, downloading it the first time.
#
# COBOL Check is archived, so there will be no newer version. The commit and
# the checksum pin the exact file: a changed download is never run.
set -euo pipefail
VERSION=0.2.19
COMMIT=c79624bd286d5f08f156ccce755bc5d4fffd1909
SHA256=4e8b703e36eca4c32d3f1fc360a9ef7e991b21c31142d6b4548297483fe64b79
URL="https://raw.githubusercontent.com/openmainframeproject/cobol-check/$COMMIT/build/distributions/cobol-check-$VERSION.zip"

TOOLS="$(cd "$(dirname "$0")/.." && pwd)/.tools"
ZIP="$TOOLS/cobol-check-$VERSION.zip"
DIR="$TOOLS/cobol-check-$VERSION"
JAR="$DIR/bin/cobol-check-$VERSION.jar"

if [[ ! -f $JAR ]]; then
  mkdir -p "$TOOLS"
  echo "downloading COBOL Check $VERSION" >&2
  curl -fsSL --retry 3 -o "$ZIP" "$URL"
  echo "$SHA256  $ZIP" | sha256sum --check --quiet >&2
  python3 -I -m zipfile -e "$ZIP" "$DIR"
fi
echo "$JAR"
