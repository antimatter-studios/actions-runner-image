#!/usr/bin/env bash
set -euo pipefail

root=$1
[[ $root == /* ]]
mkdir -p "$root"
export RUSTUP_HOME="$root/rustup" CARGO_HOME="$root/cargo"
unset RUSTUP_TOOLCHAIN
version=1.95.0
host=x86_64-unknown-linux-gnu
init="$root/rustup-init"
curl --fail --silent --show-error --location --retry 3 -o "$init" \
    "https://static.rust-lang.org/rustup/archive/1.29.3/$host/rustup-init"
printf '%s  %s\n' b1c8cb14e30889e7e2999e6b69e62d9e9b9ffc0f4df8180564d306d9680e6c55 "$init" | sha256sum --check
chmod +x "$init"
"$init" -y --no-modify-path --default-host "$host" --default-toolchain none
"$CARGO_HOME/bin/rustup" set auto-self-update disable
"$CARGO_HOME/bin/rustup" toolchain install "$version" --profile minimal \
    --component clippy,rustfmt,llvm-tools-preview,rust-src \
    --target i686-unknown-linux-gnu,wasm32-unknown-unknown,aarch64-apple-darwin
