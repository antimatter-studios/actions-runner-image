#!/usr/bin/env bash
set -euo pipefail

fail() { printf 'Layer %s: %s\n' "${TOOL:-cleanup}" "$*" >&2; exit 1; }

cleanup() {
    local state=$1 target
    [[ $state == "${RUNNER_TEMP:?}"/tool-layer.* && $state != *'/../'* && ${state#"$RUNNER_TEMP"/} != */* ]] ||
        fail 'invalid cleanup directory'
    if [[ -f $state/target ]]; then
        read -r target < "$state/target"
        [[ $target =~ ^/opt/tool-layer\.[a-zA-Z0-9]{8}$ ]] || fail 'invalid mount path'
        if mountpoint -q "$target"; then sudo -n umount "$target"; fi
        if [[ -d $target ]]; then sudo -n rmdir "$target"; fi
    fi
    rm -rf -- "$state"
}

case "$1" in
    select)
        [[ $(uname -sm) == 'Linux x86_64' ]] || fail 'requires Linux x86_64'
        [[ -r $MANIFEST ]] || fail "cannot read manifest $MANIFEST"
        mapfile -t matches < <(awk -F '\t' -v tool="$TOOL" '$1 == tool' "$MANIFEST")
        [[ ${#matches[@]} == 1 ]] || fail "expected one entry in $MANIFEST, found ${#matches[@]}"
        IFS=$'\t' read -r _ file digest extra <<< "${matches[0]}"
        [[ $file =~ ^[a-zA-Z0-9][a-zA-Z0-9._-]*\.tar\.zst$ &&
           $digest =~ ^[0-9a-f]{64}$ && -z $extra ]] || fail 'invalid manifest entry'
        layer="/opt/tool-layers/$digest/$file"
        if [[ -e $layer || -L $layer ]]; then
            [[ -f $layer && ! -L $layer ]] || fail "invalid local archive $layer"
            options=$(findmnt -n -o VFS-OPTIONS -T "$layer")
            [[ ,$options, == *,ro,* ]] || fail "local archive is not on a read-only mount: $layer"
        else
            layer=
        fi
        printf 'Selected %s: %s (%s)\n' "$TOOL" "$file" "$digest"
        state=$(mktemp -d "${RUNNER_TEMP:?}/tool-layer.XXXXXXXX")
        printf '%s\t%s\n' "$file" "$digest" > "$state/selection"
        printf 'state=%s\nlocal=%s\n' "$state" "$layer" >> "$GITHUB_OUTPUT"
        ;;
    mount)
        : "${STATE:?missing layer state}"
        IFS=$'\t' read -r file digest < "$STATE/selection"
        archive=${LOCAL_LAYER:-"$STATE/download/$file"}
        [[ -f $archive ]] || fail "archive missing: $archive"
        printf '%s  %s\n' "$digest" "$archive" | sha256sum --check ||
            fail "SHA-256 mismatch: $archive"
        download=0
        if [[ -z $LOCAL_LAYER ]]; then download=$(stat -c %s "$archive"); fi
        if [[ ${RUNNER_ENVIRONMENT:-} == self-hosted &&
              $(findmnt -n -o PROPAGATION -T /opt) == *shared* ]]; then
            fail '/opt is on a shared mount'
        fi
        mkdir "$STATE"/{lower,upper,work}
        /usr/bin/time -f %O -o "$STATE/blocks" \
            tar --zstd --no-same-owner --no-same-permissions -xf "$archive" -C "$STATE/lower"
        [[ -d $STATE/lower/bin ]] || fail 'archive has no bin directory'
        target=$(sudo -n mktemp -d /opt/tool-layer.XXXXXXXX)
        printf '%s\n' "$target" > "$STATE/target"
        sudo -n mount -t overlay \
            -o "nosuid,nodev,userxattr,lowerdir=$STATE/lower,upperdir=$STATE/upper,workdir=$STATE/work" \
            overlay "$target" || fail "OverlayFS mount failed at $target"
        printf '%s/bin\n' "$target" >> "$GITHUB_PATH"
        printf 'root=%s\nunpack-write-bytes=%s\ndownload-bytes=%s\n' \
            "$target" "$((512 * $(cat "$STATE/blocks")))" "$download" >> "$GITHUB_OUTPUT"
        ;;
    cleanup) cleanup "$2" ;;
    *) fail "unknown command $1" ;;
esac
