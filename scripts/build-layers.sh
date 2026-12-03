#!/usr/bin/env bash
set -euo pipefail

out=$1
shift
(( $# > 0 )) || { echo 'Pass at least one tool name.' >&2; exit 1; }
root=$(cd "$(dirname "$0")/.." && pwd)
mkdir -p "$out"
out=$(cd "$out" && pwd)
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

for name in "$@"; do
    [[ $name =~ ^[a-z0-9][a-z0-9.-]*$ && -f $root/tools/$name/install.sh ]] || {
        echo "Unknown tool: $name" >&2
        exit 1
    }
    mkdir "$work/$name"
    bash "$root/tools/$name/install.sh" "$work/$name"
    printf 'original layer file\n' > "$work/$name/layer-example.txt"
    tar --zstd -cf "$out/$name-linux-x64.tar.zst" -C "$work/$name" .
done
