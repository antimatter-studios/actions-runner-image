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

archive="$RUNNER_TEMP/tool-layers/$name/$name-linux-x64.tar.zst"
[[ -f $archive ]] || fail "missing layer for '$name': $archive"
[[ -f $archive.sha256 ]] || fail "missing SHA-256 for '$name': $archive.sha256"
read -r digest _ < "$archive.sha256" || fail "cannot read SHA-256 for '$name'"
[[ $digest =~ ^[0-9a-f]{64}$ ]] || fail "invalid SHA-256 for '$name'"
printf '%s  %s\n' "$digest" "$archive" | sha256sum --check ||
    fail "SHA-256 mismatch for '$name'"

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
