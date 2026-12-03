#!/usr/bin/env bash
set -euo pipefail

version=v22.23.5
file="node-$version-linux-x64.tar.xz"
# SHA-256 from https://nodejs.org/en/blog/release/v22.23.5
digest=cdeb8670a0c81f51b4dc4ac61919f9b1ad917b304bf8221eb939570663d240f8
archive=$(mktemp)
trap 'rm -f -- "$archive"' EXIT
curl --fail --silent --show-error --location --retry 3 \
    "https://nodejs.org/dist/$version/$file" -o "$archive"
printf '%s  %s\n' "$digest" "$archive" | sha256sum --check
tar -xJf "$archive" --strip-components=1 -C "$1"
