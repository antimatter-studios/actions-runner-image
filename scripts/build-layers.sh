#!/usr/bin/env bash
set -euo pipefail

out=$1
scripts=$(dirname "$0")
mkdir -p "$out"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT

bash "$scripts/install-rust.sh" "$work/rust"
bash "$scripts/install-node.sh" "$work"

# The list travels with these exact archives in the example's same-run artifact.
# Columns: name, layer file, SHA-256, mount folder, bin relative to the mount.
printf '# name\tlayer file\tSHA-256\tmount folder\tbin\n' > "$out/layers.tsv"
pack() {
    local name=$1 tree=$2 file=$1-linux-x64.tar.zst digest
    printf 'original layer file\n' > "$tree/layer-example.txt"
    tar --zstd -cf "$out/$file" -C "$tree" .
    digest=$(sha256sum < "$out/$file")
    printf '%s\t%s\t%s\t/opt/tools/%s\tbin\n' \
        "$name" "$file" "${digest%% *}" "$name" >> "$out/layers.tsv"
}
pack rust-1.95.0 "$work/rust/rustup/toolchains/1.95.0-x86_64-unknown-linux-gnu"
pack node-22 "$work/node"
cat "$out/layers.tsv"
