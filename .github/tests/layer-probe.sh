#!/usr/bin/env bash
set -euo pipefail

probe=$1
work=$(mktemp -d "$RUNNER_TEMP/tool-probe.XXXXXXXX")
target=$(sudo -n mktemp -d /opt/tool-probe.XXXXXXXX)
cleanup() {
    for path in "$target/view" "$target/lower"; do
        if mountpoint -q "$path"; then sudo -n umount "$path"; fi
    done
    sudo -n rmdir "$target"/{view,lower} "$target"
    rm -rf -- "$work"
}
trap cleanup EXIT
sudo -n chmod 755 "$target"
sudo -n mkdir "$target"/{lower,view}
chmod +x "$probe"/bin/*
mkdir "$work"/{upper,work}

probe_mount() {
    local label=$1
    shift
    local result='mount failed'
    if timeout 20s "$@" && mountpoint -q "$target/lower"; then
        result='mounted, read failed'
        if [[ $(cat "$target/lower/value") == 'tool layer probe' ]]; then
            result='read OK, overlay failed'
            if sudo -n mount -t overlay \
                -o "nosuid,nodev,userxattr,lowerdir=$target/lower,upperdir=$work/upper,workdir=$work/work" \
                overlay "$target/view"; then
                if [[ $(cat "$target/view/value") == 'tool layer probe' ]] &&
                    touch "$target/view/scratch" && [[ ! -e $target/lower/scratch ]]; then
                    result='read and overlay OK'
                else
                    result='mounted, overlay read or write failed'
                fi
                sudo -n umount "$target/view"
                rm -f "$work/upper/scratch"
            fi
        fi
    fi
    if mountpoint -q "$target/lower"; then sudo -n umount "$target/lower"; fi
    printf '%s: %s\n' "$label" "$result" | tee -a "$GITHUB_STEP_SUMMARY"
}

probe_mount 'SquashFS loop' sudo -n mount -t squashfs -o loop,ro,nosuid,nodev \
    "$probe/test.squashfs" "$target/lower"
probe_mount 'EROFS loop' sudo -n mount -t erofs -o loop,ro,nosuid,nodev \
    "$probe/test.erofs" "$target/lower"
probe_mount 'SquashFS FUSE' sudo -n env "PATH=$probe/bin:$PATH" "LD_LIBRARY_PATH=$probe/lib" \
    "$probe/bin/squashfuse" -o ro,allow_other "$probe/test.squashfs" "$target/lower"
probe_mount 'EROFS FUSE' sudo -n env "PATH=$probe/bin:$PATH" "LD_LIBRARY_PATH=$probe/lib" \
    "$probe/bin/erofsfuse" -o ro,allow_other "$probe/test.erofs" "$target/lower"
