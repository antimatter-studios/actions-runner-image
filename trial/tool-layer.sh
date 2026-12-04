#!/usr/bin/env bash
# Trial: put one tool layer on PATH.
# Fast path: the node already holds the layer read-only at /opt/tool-layers/<name>
# (a Kubernetes image volume, kept once per node by containerd). Mount it with a
# small private copy-on-write upper at /opt/tools/<name>; nothing of the tool is copied.
# Fallback (GitHub-hosted, or a pod without the volume): download the OCI layer and extract it.
set -euo pipefail
name=${1:?tool name}
[[ $name =~ ^[a-z0-9][a-z0-9.-]*$ ]] || { echo "bad tool name" >&2; exit 1; }
registry=${TOOL_LAYER_REGISTRY:-ghcr.io}
repo=${TOOL_LAYER_REPO:-antimatter-studios/tool-layer}
tag=${TOOL_LAYER_TAG_PREFIX:-trial-}$name
lower=${TOOL_LAYER_DIR:-/opt/tool-layers}/$name
target=/opt/tools/$name
tmp=${RUNNER_TEMP:-/tmp}
if [[ -x $lower/bin/${TOOL_LAYER_PROBE:-.} || -d $lower/bin ]] && [[ ${TOOL_LAYER_FORCE_EXTRACT:-} != 1 ]]; then
    scratch=$(mktemp -d "$tmp/tool-$name.XXXXXX")
    mkdir "$scratch/upper" "$scratch/work"
    sudo -n mkdir -p "$target"
    sudo -n mount -t overlay -o "userxattr,lowerdir=$lower,upperdir=$scratch/upper,workdir=$scratch/work" "tool-$name" "$target"
    echo "tool-layer: $name mounted from $lower (copy-on-write upper $scratch/upper)"
else
    base="http://$registry/v2/$repo"; auth=()
    [[ $registry == *.* && $registry != 10.* ]] && base="https://$registry/v2/$repo"
    if [[ $registry == ghcr.io ]]; then
        t=$(curl -fsS "https://ghcr.io/token?scope=repository:$repo:pull" | sed -n 's/.*"token":"\([^"]*\)".*/\1/p')
        auth=(-H "Authorization: Bearer $t")
    fi
    accept='application/vnd.oci.image.index.v1+json,application/vnd.docker.distribution.manifest.list.v2+json,application/vnd.oci.image.manifest.v1+json,application/vnd.docker.distribution.manifest.v2+json'
    manifest=$(curl -fsS "${auth[@]}" -H "Accept: $accept" "$base/manifests/$tag")
    if printf '%s' "$manifest" | grep -q 'image.index\|manifest.list'; then
        # Pick the linux/amd64 image from the index (first entry; attestations follow it).
        ref=$(printf '%s' "$manifest" | tr -d ' \n' | grep -o '"digest":"sha256:[0-9a-f]*"' | head -1 | cut -d'"' -f4)
        manifest=$(curl -fsS "${auth[@]}" -H "Accept: $accept" "$base/manifests/$ref")
    fi
    digest=$(printf '%s' "$manifest" | tr -d ' \n' | grep -o '"digest":"sha256:[0-9a-f]*"' | tail -1 | cut -d'"' -f4)
    dl=$(mktemp -d "$tmp/tool-dl-$name.XXXXXX")
    curl -fsSL "${auth[@]}" -o "$dl/layer.tgz" "$base/blobs/$digest"
    [[ "sha256:$(sha256sum < "$dl/layer.tgz" | cut -d' ' -f1)" == "$digest" ]] || { echo "digest mismatch" >&2; exit 1; }
    sudo -n mkdir -p "$target"; sudo -n chown "$(id -u):$(id -g)" "$target"
    tar -xzf "$dl/layer.tgz" -C "$target"
    rm -rf "$dl"
    echo "tool-layer: $name downloaded and extracted to $target"
fi
echo "$target/bin" >> "${GITHUB_PATH:-$tmp/github_path}"
