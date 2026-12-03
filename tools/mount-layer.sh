#!/usr/bin/env bash
set -euo pipefail

fail() {
    echo "Tool layers: $*" >&2
    exit 1
}

name=${1:-}
[[ $name =~ ^[a-z0-9][a-z0-9.-]*$ ]] || fail 'expected a tool name'
[[ ${RUNNER_OS:-} == Linux && ${RUNNER_ARCH:-} == X64 ]] || fail 'requires Linux x86_64'

case ${RUNNER_TEMP:?RUNNER_TEMP is required} in
    *[,:\\]*) fail 'RUNNER_TEMP contains a comma, colon or backslash' ;;
esac

checksum="$(dirname "$0")/layer.sha256"
[[ -f $checksum ]] || fail "missing committed SHA-256 for '$name'"
read -r digest < "$checksum" || fail "cannot read SHA-256 for '$name'"
[[ $digest =~ ^[0-9a-f]{64}$ ]] || fail "invalid SHA-256 for '$name'"

target="/opt/tools/$name"
if [[ ${RUNNER_ENVIRONMENT:-} == self-hosted ]]; then
    for folder in /opt /opt/tools; do
        [[ -d $folder ]] || continue
        propagation=$(findmnt -n -o PROPAGATION --target "$folder") ||
            fail "cannot read mount propagation for $folder"
        [[ $propagation != *shared* ]] || fail "$folder is on a shared mount"
    done
fi
marker="$RUNNER_TEMP/tool-$name-$digest.mount"
if [[ -f $marker ]]; then
    read -r source < "$marker" || fail "cannot read mount record for '$name'"
    if [[ -n $source && $(findmnt -rn -t overlay -o SOURCE --mountpoint "$target") == "$source" ]]; then
        printf '%s\n' "$target/bin" >> "$GITHUB_PATH"
        exit 0
    fi
fi
[[ ! -e $target && ! -L $target ]] || fail "mount folder already exists: $target"

file="$name-linux-x64-$digest.tar.zst"
local_dir=${TOOL_LAYER_LOCAL_DIR:-/opt/tool-layers}
local_tree="$local_dir/$digest"
lower=
archive=
if [[ -d $local_tree/bin && -x $local_tree/bin ]]; then
    # The server verifies shared folders before placing them under the archive's hash.
    case $local_tree in
        *[,:\\]*) fail 'local layer path contains a comma, colon or backslash' ;;
    esac
    lower=$local_tree
elif [[ -n ${TOOL_LAYER_LOCAL_DIR:-} ]]; then
    [[ ! -e $local_tree && ! -L $local_tree ]] || fail "invalid local layer folder for '$name': $local_tree"
    archive="$local_dir/$file"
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
    timeout 240s curl --disable --fail --silent --show-error --location --globoff \
        --connect-timeout 10 --max-time 120 --retry 3 --retry-max-time 180 \
        --proto "=$protocol" --proto-redir "=$protocol" --output "$archive" "$url" ||
        fail "missing or unavailable layer for '$name': $url"
fi

scratch=$(mktemp -d "$RUNNER_TEMP/tool-mount.XXXXXX")
mkdir "$scratch/upper" "$scratch/work"
if [[ -n $archive ]]; then
    actual_digest=$(sha256sum < "$archive") || fail "cannot read layer for '$name': $archive"
    [[ ${actual_digest%% *} == "$digest" ]] || fail "SHA-256 mismatch for '$name': $archive"
    lower="$scratch/lower"
    mkdir "$lower"
    tar --zstd --no-same-owner --no-same-permissions -xf "$archive" -C "$lower"
    [[ -d $lower/bin ]] || fail "missing bin folder in layer '$name'"
fi

sudo -n mkdir -p /opt/tools
sudo -n mkdir "$target" || fail "mount folder already exists or could not be created: $target"
# Use a unique source in mountinfo to recognize this exact mount on the next step.
source="${scratch##*/}"
printf '%s\n' "$source" > "$marker"
sudo -n mount -t overlay -o \
    "nosuid,nodev,userxattr,lowerdir=$lower,upperdir=$scratch/upper,workdir=$scratch/work" \
    "$source" "$target" || fail "OverlayFS mount failed for '$name' at $target"
printf '%s\n' "$target/bin" >> "$GITHUB_PATH"
