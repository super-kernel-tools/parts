#!/bin/sh
# Repacks the official archives of one Zig version, as zig/<version>.tsv lists them, from .tar.xz into .tar.gz, for a
# machine that cannot unpack .tar.xz. Each official archive is checked against its published SHA-256 before it is
# read, and its tar stream against the table twice: once unpacked, and once more from the .tar.gz that was written.
# The .tar.gz thus holds byte for byte the official tar stream, and gzip -n records no name or time in it, so the same
# gzip gives the same bytes on every run.
#
# The official archives come from Zig's community mirrors, tried in random order as Zig asks, and from ziglang.org
# last. With ZIG_ARCHIVES naming a directory that holds them already, they are read from there and nothing is
# downloaded.
#
# Usage: [ZIG_ARCHIVES=<directory>] pack.sh <version> <directory>
set -eu

version=$1
directory=$2
table=$(dirname "$0")/$version.tsv
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

sha256() {
    sha256sum "$1" | cut -d ' ' -f 1
}

# Sets archive to the official archive <file>, checked against its published digest <expected>, and downloads it into
# the work directory when it is not in ZIG_ARCHIVES.
fetch() {
    file=$1
    expected=$2

    if [ -n "${ZIG_ARCHIVES:-}" ]; then
        archive=$ZIG_ARCHIVES/$file

        if [ "$(sha256 "$archive")" != "$expected" ]; then
            echo "$archive does not match its published digest $expected." >&2
            exit 1
        fi

        return
    fi

    archive=$work/$file

    if [ ! -f "$work/sources" ]; then
        # When the list of mirrors cannot be read, ziglang.org is the only source.
        curl -fsSL --retry 3 --max-time 60 https://ziglang.org/download/community-mirrors.txt |
            grep '^https://' | shuf >"$work/sources" || true
        echo "https://ziglang.org/download/$version" >>"$work/sources"
    fi

    while read -r source <&4; do
        if curl -fsSL --retry 2 --connect-timeout 20 --max-time 900 --output "$archive" \
            "$source/$file?source=github-super-kernel-tools-parts"; then
            if [ "$(sha256 "$archive")" = "$expected" ]; then
                echo "Downloaded $file from $source."
                return
            fi

            echo "$file from $source does not match its published digest $expected." >&2
        fi

        rm -f "$archive"
    done 4<"$work/sources"

    echo "No source gave $file with its published digest $expected." >&2
    exit 1
}

mkdir -p "$directory"
grep -v '^#' "$table" >"$work/table"

while IFS="$(printf '\t')" read -r target archive_sha tar_sha tar_size <&3; do
    name=zig-$target-$version
    fetch "$name.tar.xz" "$archive_sha"

    xz -dc "$archive" >"$work/$name.tar"
    actual_sha=$(sha256 "$work/$name.tar")
    actual_size=$(wc -c <"$work/$name.tar" | tr -d ' ')

    if [ "$actual_sha" != "$tar_sha" ] || [ "$actual_size" != "$tar_size" ]; then
        echo "The tar stream of $name.tar.xz has the SHA-256 $actual_sha and $actual_size bytes," \
            "not $tar_sha and $tar_size." >&2
        exit 1
    fi

    gzip -n -9 <"$work/$name.tar" >"$directory/$name.tar.gz"
    rm -f "$work/$name.tar" "$work/$name.tar.xz"
    repacked=$(gzip -dc "$directory/$name.tar.gz" | sha256sum | cut -d ' ' -f 1)

    if [ "$repacked" != "$tar_sha" ]; then
        echo "$name.tar.gz holds a tar stream with the SHA-256 $repacked, not $tar_sha." >&2
        exit 1
    fi

    size=$(wc -c <"$directory/$name.tar.gz" | tr -d ' ')
    echo "Repacked $name.tar.gz: $size bytes, SHA-256 $(sha256 "$directory/$name.tar.gz")."
done 3<"$work/table"
