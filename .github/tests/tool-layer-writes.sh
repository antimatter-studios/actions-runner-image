#!/usr/bin/env bash
set -euo pipefail

layers="$RUNNER_TEMP/tool-layers"
while IFS=$'\t' read -r name file digest target _; do
    [[ $name == '# name' ]] && continue
    printf 'changed in the job\n' > "$target/layer-example.txt"
    grep -Fx 'changed in the job' "$target/layer-example.txt"
    grep -Fx 'changed in the job' "$LAYER_STATE/$name/upper/layer-example.txt"
    grep -Fx 'original layer file' "$LAYER_STATE/$name/lower/layer-example.txt"
    printf '%s  %s\n' "$digest" "$layers/$file" | sha256sum --check
done < "$layers/layers.tsv"
