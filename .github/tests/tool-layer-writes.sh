#!/usr/bin/env bash
set -euo pipefail

layers="$RUNNER_TEMP/tool-layers"
while IFS=$'\t' read -r name file digest target _; do
    [[ $name == '# name' ]] && continue
    options=$(findmnt -n -o OPTIONS --mountpoint "$target")
    lower=${options#*lowerdir=}
    lower=${lower%%,*}
    upper=${options#*upperdir=}
    upper=${upper%%,*}
    printf 'changed in the job\n' > "$target/layer-example.txt"
    grep -Fx 'changed in the job' "$target/layer-example.txt"
    grep -Fx 'changed in the job' "$upper/layer-example.txt"
    grep -Fx 'original layer file' "$lower/layer-example.txt"
    printf '%s  %s\n' "$digest" "$layers/$file" | sha256sum --check
done < "$layers/layers.tsv"
