#!/usr/bin/env bash
set -euo pipefail

test "$(command -v cargo)" = /opt/tools/rust-1.95/bin/cargo
test "$(command -v rustc)" = /opt/tools/rust-1.95/bin/rustc
test "$(command -v cargo-clippy)" = /opt/tools/rust-1.95/bin/cargo-clippy
test "$(command -v clippy-driver)" = /opt/tools/rust-1.95/bin/clippy-driver
test "$(command -v cargo-fmt)" = /opt/tools/rust-1.95/bin/cargo-fmt
test "$(command -v rustfmt)" = /opt/tools/rust-1.95/bin/rustfmt
test "$(command -v node)" = /opt/tools/node-22/bin/node
cargo --version | grep -E '^cargo 1\.95\.0 '
rustc --version | grep -E '^rustc 1\.95\.0 '
node --version | grep -Fx 'v22.23.5'

demo=$(mktemp -d "$RUNNER_TEMP/layer-demo.XXXXXX")
cargo init --vcs none --name layer_demo "$demo"
cargo run --offline --manifest-path "$demo/Cargo.toml" | grep -Fx 'Hello, world!'
cargo clippy --offline --manifest-path "$demo/Cargo.toml"
cargo fmt --manifest-path "$demo/Cargo.toml" --check
printf 'console.log("Hello from the Node layer");\n' > "$demo/demo.js"
node "$demo/demo.js" | grep -Fx 'Hello from the Node layer'

for name in rust-1.95 node-22; do
    target="/opt/tools/$name"
    options=$(findmnt -n -t overlay -o OPTIONS --mountpoint "$target")
    lower=${options#*lowerdir=}
    lower=${lower%%,*}
    upper=${options#*upperdir=}
    upper=${upper%%,*}
    if [[ $name == node-22 ]]; then
        test "$lower" = "$TOOL_LAYER_LOCAL_DIR/$(cat "$TOOL_LAYER_TEST_DIR/$name/layer.sha256")"
    fi
    printf 'changed in the job\n' > "$target/layer-example.txt"
    grep -Fx 'changed in the job' "$target/layer-example.txt"
    grep -Fx 'changed in the job' "$upper/layer-example.txt"
    grep -Fx 'original layer file' "$lower/layer-example.txt"
done
