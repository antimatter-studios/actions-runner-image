#!/usr/bin/env bash
set -euo pipefail
export LC_ALL=C TZ=UTC
umask 022

out=$(realpath -m "$1")
mkdir -p "$out/probe"
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
bash "$(dirname "$0")/install-rust.sh" "$work/install"
tree="$work/install/rustup/toolchains/1.95.0-x86_64-unknown-linux-gnu"
file=rust-1.95.0-linux-x64.tar.zst

# Keep toolchain paths relative and normalize archive metadata.
pack_tar() {
    tar --format=gnu --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
        -C "$tree" -cf - . | zstd -q -6 -T1 -o "$1"
}
pack_tar "$out/$file"
pack_tar "$work/repeat.tar.zst"
cmp "$out/$file" "$work/repeat.tar.zst"
read -r digest _ < <(sha256sum "$out/$file")
printf 'rust@1.95.0\t%s\t%s\n' "$file" "$digest" > "$out/layers.tsv"
cat "$out/layers.tsv"
stat -c '%s bytes %n' "$out/$file"

pack_images() {
    local dir=$1 dest=$2
    mksquashfs "$dir" "$dest.squashfs" -noappend -no-xattrs -all-root \
        -mkfs-time 0 -all-time 0 -comp zstd -processors 2 -no-progress
    mkfs.erofs -T0 --all-root -U 00000000-0000-0000-0000-000000000001 -zlz4hc "$dest.erofs" "$dir"
}
pack_images "$tree" "$work/rust"
{
    printf 'Rust 1.95.0 layer bytes\n'
    du --apparent-size --block-size=1 -s "$tree" | awk '{print "unpacked apparent bytes: " $1}'
    stat -c '%s bytes %n' "$out/$file" "$work/rust.squashfs" "$work/rust.erofs"
    dpkg-query -W tar zstd squashfs-tools erofs-utils
} | tee "$out/sizes.txt"

# Probe the same formats and compression on both runners with a tiny payload.
mkdir "$work/fixture"
chmod 777 "$work/fixture"
printf 'tool layer probe\n' > "$work/fixture/value"
pack_images "$work/fixture" "$out/probe/test"
mkdir "$out/probe/bin" "$out/probe/lib"
# erofsfuse uses libfuse2. Extract its helper without replacing Ubuntu's fuse3.
(
    cd "$work"
    apt-get download fuse
    dpkg-deb -x fuse_*.deb fuse2
)
fuse2=$(find "$work/fuse2" -type f -name fusermount -print -quit)
for binary in "$(command -v squashfuse)" "$(command -v erofsfuse)" "$(command -v fusermount3)" "$fuse2"; do
    install -m 755 "$binary" "$out/probe/bin/${binary##*/}"
    # The two Ubuntu runners supply glibc. Ship the readers' other dependencies.
    while read -r lib; do
        cp -L "$lib" "$out/probe/lib/"
    done < <(ldd "$binary" | awk '$2 == "=>" && $3 ~ /^\// && $1 !~ /^lib(c|m|dl|pthread|rt)\.so/ {print $3}')
done
