#!/usr/bin/env bash
set -euo pipefail

fail() {
    echo "Tool layers: $*" >&2
    exit 1
}

name=${1:-}
[[ $name =~ ^[a-z0-9][a-z0-9.-]*$ ]] || fail 'expected a tool name'
[[ ${RUNNER_OS:-} == Linux && ${RUNNER_ARCH:-} == X64 ]] || fail 'requires Linux x86_64'

target="/opt/tools/$name"
if [[ ${RUNNER_ENVIRONMENT:-} == self-hosted ]]; then
    for folder in /opt /opt/tools; do
        [[ -d $folder ]] || continue
        propagation=$(findmnt -n -o PROPAGATION --target "$folder") ||
            fail "cannot read mount propagation for $folder"
        [[ $propagation != *shared* ]] || fail "$folder is on a shared mount"
    done
fi
[[ ! -e $target && ! -L $target ]] || fail "mount folder already exists: $target"

checksum="$(dirname "$0")/layer.sha256"
[[ -f $checksum ]] || fail "missing committed SHA-256 for '$name'"
read -r digest < "$checksum" || fail "cannot read SHA-256 for '$name'"
[[ $digest =~ ^[0-9a-f]{64}$ ]] || fail "invalid SHA-256 for '$name'"

file="$name-linux-x64-$digest.tar.zst"
if [[ -n ${TOOL_LAYER_LOCAL_DIR:-} ]]; then
    archive="$TOOL_LAYER_LOCAL_DIR/$file"
    [[ -r $archive && -f $archive ]] || fail "missing or unreadable local layer for '$name': $archive"
else
    url="https://github.com/antimatter-studios/actions-runner-image/releases/download/$name/$file"
    protocol=https
    if [[ ${GITHUB_EVENT_NAME:-} == pull_request &&
          ${GITHUB_REPOSITORY:-} == antimatter-studios/actions-runner-image &&
          -n ${TOOL_LAYER_TEST_DIR:-} ]]; then
        url="file://$TOOL_LAYER_TEST_DIR/$name/$name-linux-x64.tar.zst"
        protocol='file'
    fi

    download=$(mktemp -d "$RUNNER_TEMP/tool-download.XXXXXX")
    trap 'rm -rf -- "$download"' EXIT
    archive="$download/$file"
    curl --disable --fail --silent --show-error --location --globoff \
        --proto "=$protocol" --proto-redir "=$protocol" --output "$archive" "$url" ||
        fail "missing or unavailable layer for '$name': $url"
fi
actual_digest=$(sha256sum < "$archive") || fail "cannot read layer for '$name': $archive"
[[ ${actual_digest%% *} == "$digest" ]] || fail "SHA-256 mismatch for '$name': $archive"

scratch=$(mktemp -d "$RUNNER_TEMP/tool-mount.XXXXXX")
mkdir "$scratch/lower" "$scratch/upper" "$scratch/work"
tar --zstd --no-same-owner --no-same-permissions -xf "$archive" -C "$scratch/lower"
[[ -d $scratch/lower/bin ]] || fail "missing bin folder in layer '$name'"

sudo -n mkdir -p /opt/tools
sudo -n mkdir "$target" || fail "mount folder already exists or could not be created: $target"
sudo -n mount -t overlay -o \
    "nosuid,nodev,userxattr,lowerdir=$scratch/lower,upperdir=$scratch/upper,workdir=$scratch/work" \
    overlay "$target" || fail "OverlayFS mount failed for '$name' at $target"
printf '%s\n' "$target/bin" >> "$GITHUB_PATH"
