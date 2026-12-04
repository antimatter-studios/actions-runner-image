#!/usr/bin/env bash
# Stands in for one job: step 1 and 2 are the two `uses:` lines, step 3 a later `run:` step.
set -euo pipefail
export RUNNER_TEMP=/home/runner/_work/_temp GITHUB_PATH=/home/runner/_work/_temp/github_path
mkdir -p "$RUNNER_TEMP"; : > "$GITHUB_PATH"
s=$(date +%s.%N)
bash /trial/tool-layer.sh rust-1.95
bash /trial/tool-layer.sh node-22
e=$(date +%s.%N)
echo "SETUP_SECONDS $(echo "$e - $s" | bc)"
env -i HOME=/home/runner PATH="$(tac "$GITHUB_PATH" | paste -sd:):/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin" bash -c '
  for c in rustc cargo clippy-driver cargo-clippy rustfmt node npm; do printf "%-14s %s\n" "$c" "$(command -v $c)"; done
  rustc -V; cargo -V; cargo clippy -V; rustfmt -V; echo "node $(node -v)"; echo "npm $(npm -v)"
  cd "$(mktemp -d /home/runner/_work/_temp/hello.XXXX)"; echo "fn main(){println!(\"hello\");}" > h.rs; rustc -O h.rs -o h && ./h
  node -e "console.log(\"node ok\")"'
echo "WORK_BYTES $(du -sb /home/runner/_work | cut -f1) TMP_BYTES $(du -sb /tmp | cut -f1)"
sync
echo JOB_DONE
