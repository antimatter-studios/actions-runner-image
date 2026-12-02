#!/usr/bin/env bash
set -euo pipefail

mode=$1
work=$(mktemp -d "$RUNNER_TEMP/rust-smoke.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
if [[ $mode == baseline ]]; then
    /usr/bin/time -f %O -o "$work/install-blocks" bash scripts/install-rust.sh "$work/install"
    toolchain="$work/install/rustup/toolchains/1.95.0-x86_64-unknown-linux-gnu"
    export PATH="$toolchain/bin:$PATH"
else
    toolchain=${LAYER_ROOT:?}
    [[ $(command -v cargo) == "$toolchain/bin/cargo" ]]
    [[ $(command -v rustc) == "$toolchain/bin/rustc" ]]
    [[ $(findmnt -n -o FSTYPE -T "$toolchain") == overlay ]]
    printf 'private upper\n' > "$toolchain/.test-write"
    [[ -f $LAYER_STATE/upper/.test-write && ! -e $LAYER_STATE/lower/.test-write ]]
fi

export CARGO_HOME="$work/cargo-home" CARGO_TARGET_DIR="$work/target"
mkdir -p "$work/crate/src"
cd "$work/crate"
printf '[package]\nname = "layer-smoke"\nversion = "0.1.0"\nedition = "2024"\n' > Cargo.toml
printf 'fn main() { println!("tool layer OK"); }\n' > src/main.rs
version=$(rustc --version)
[[ $version == 'rustc 1.95.0 '* ]]
test -d "$(rustc --print sysroot)/lib/rustlib/src/rust/library"
test -x "$(rustc --print sysroot)/lib/rustlib/x86_64-unknown-linux-gnu/bin/llvm-cov"
cargo fmt --version
cargo clippy --version
for target in i686-unknown-linux-gnu wasm32-unknown-unknown aarch64-apple-darwin; do
    compgen -G "$(rustc --print target-libdir --target "$target")/libstd-*.rlib" > /dev/null
done
/usr/bin/time -f %O -o "$work/build-blocks" cargo build --offline
[[ $("$CARGO_TARGET_DIR/debug/layer-smoke") == 'tool layer OK' ]]
{
    printf '%s compile process output bytes: %s\n' "$mode" "$((512 * $(cat "$work/build-blocks")))"
    if [[ $mode == baseline ]]; then
        printf 'Fresh rustup install process output bytes: %s\n' "$((512 * $(cat "$work/install-blocks")))"
    else
        printf 'Staged layer payload bytes: %s\n' "$DOWNLOAD_BYTES"
        printf 'Layer extraction process output bytes: %s\n' "$UNPACK_BYTES"
        printf 'Overlay upper allocated bytes: %s\n' "$(du -s --block-size=1 "$LAYER_STATE/upper" | cut -f1)"
        cat "$LAYER_STATE/download/sizes.txt"
    fi
} | tee -a "$GITHUB_STEP_SUMMARY"
