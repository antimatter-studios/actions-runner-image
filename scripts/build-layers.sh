#!/usr/bin/env bash
set -euo pipefail

out=$1
scripts=$(dirname "$0")
mkdir -p "$out"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

bash "$scripts/install-rust.sh" "$work/rust"
bash "$scripts/install-node.sh" "$work"

pack() {
    local file=$1-linux-x64.tar.zst tree=$2
    printf 'original layer file\n' > "$tree/layer-example.txt"
    tar --zstd -cf "$out/$file" -C "$tree" .
    (cd "$out" && sha256sum -- "$file" > "$file.sha256")
}
pack rust-1.95 "$work/rust/rustup/toolchains/1.95.0-x86_64-unknown-linux-gnu"
pack node-22 "$work/node"
