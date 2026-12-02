#!/usr/bin/env bash
set -euo pipefail

fail() { printf 'Tool layers: %s\n' "$*" >&2; exit 1; }

clean_up() {
    local state=$1 target
    [[ ${state%/*} == "$RUNNER_TEMP" && ${state##*/} =~ ^tool-mount\.[a-zA-Z0-9]{8}$ ]] ||
        fail 'invalid cleanup directory'
    while IFS= read -r target; do
        [[ $target =~ ^/opt/tools/[a-z0-9][a-z0-9.-]*$ ]] || fail 'invalid mount folder'
        if mountpoint -q "$target"; then sudo -n umount "$target"; fi
        sudo -n rmdir "$target"
    done < "$state/mounts"
    rm -rf -- "$state"
}

mount_tools() {
    local layers="$RUNNER_TEMP/tool-layers" name row file digest target bin archive work
    local -a paths=()
    [[ $(uname -sm) == 'Linux x86_64' ]] || fail 'requires Linux x86_64'
    [[ -r $layers/layers.tsv ]] || fail "missing layer list: $layers/layers.tsv"
    if [[ ${RUNNER_ENVIRONMENT:-} == self-hosted &&
          $(findmnt -n -o PROPAGATION -T /opt) == *shared* ]]; then
        fail '/opt is on a shared mount'
    fi
    state=$(mktemp -d "$RUNNER_TEMP/tool-mount.XXXXXXXX")
    touch "$state/mounts"
    trap 'clean_up "$state"' EXIT

    # Read each name from TOOLS and look up its row in the downloaded layer list.
    while IFS= read -r name; do
        [[ -n $name ]] || continue
        [[ $name =~ ^[a-z0-9][a-z0-9.-]*$ ]] || fail "invalid tool name '$name'"
        row=$(awk -F '\t' -v tool="$name" '$1 == tool' "$layers/layers.tsv")
        [[ -n $row ]] || fail "unknown tool '$name' in layers.tsv"
        [[ $row != *$'\n'* ]] || fail "duplicate entries for '$name' in layers.tsv"
        IFS=$'\t' read -r _ file digest target bin <<< "$row"
        [[ $file =~ ^[a-z0-9][a-z0-9.-]*\.tar\.zst$ &&
           $digest =~ ^[0-9a-f]{64}$ && $target == "/opt/tools/$name" && $bin == bin ]] ||
            fail "invalid layer row for '$name'"

        # Find the archive from this run's download and verify it before opening it.
        archive="$layers/$file"
        [[ -f $archive ]] || fail "missing layer for '$name': $archive"
        printf '%s  %s\n' "$digest" "$archive" | sha256sum --check ||
            fail "SHA-256 mismatch for '$name': $archive"

        # Mount the extracted layer with a throwaway writable upper and work folder.
        work="$state/$name"
        mkdir -p "$work"/{lower,upper,work}
        tar --zstd --no-same-owner --no-same-permissions -xf "$archive" -C "$work/lower"
        [[ -d $work/lower/$bin ]] || fail "missing $bin folder in layer '$name'"
        sudo -n mkdir -p /opt/tools
        sudo -n mkdir "$target" || fail "mount folder already exists or could not be created: $target"
        printf '%s\n' "$target" >> "$state/mounts"
        sudo -n mount -t overlay \
            -o "nosuid,nodev,userxattr,lowerdir=$work/lower,upperdir=$work/upper,workdir=$work/work" \
            overlay "$target" || fail "OverlayFS mount failed for '$name' at $target"
        paths+=("$target/$bin")
    done <<< "${TOOLS:?missing tools input}"

    [[ ${#paths[@]} -gt 0 ]] || fail 'choose at least one tool'
    # GitHub reads GITHUB_PATH and prepends these bin folders before the next step.
    printf 'state=%s\n' "$state" >> "$GITHUB_OUTPUT"
    printf '%s\n' "${paths[@]}" >> "$GITHUB_PATH"
    trap - EXIT
}

case "$1" in
    mount) mount_tools ;;
    cleanup) clean_up "$2" ;;
    *) fail "unknown command '$1'" ;;
esac
