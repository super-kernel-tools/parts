#!/bin/sh
# Packs every archive that sources/manifest.json pins, the sources and each platform's pkg-config, as the .tar.gz file
# that the manifest names. Each upstream archive is checked against its pinned SHA-256 before it is read. An upstream
# that is a gzip tar is kept byte for byte; an xz one is decompressed and compressed again with gzip -n -9, which
# records no name or time, so the same gzip gives the same bytes on every run. The tar stream is checked against its
# pinned SHA-256 and size, and, where GitHub generated the archive, the commit that its pax global header names against
# the pinned commit, twice: once from the upstream archive, and once more from the .tar.gz that was written.
#
# The upstream archives are downloaded without any credential. With SOURCES_ARCHIVES naming a directory that holds them
# already, each under its pinned upstream SHA-256 as its name, they are read from there and nothing is downloaded.
#
# Usage: [SOURCES_ARCHIVES=<directory>] pack.sh <directory>
set -eu

directory=$1
manifest=$(dirname "$0")/manifest.json
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

sha256() {
    sha256sum "$1" | cut -d ' ' -f 1
}

# Prints the commit that the pax global header at the start of the tar stream <file> names, or nothing.
pax_commit() {
    if [ "$(dd if="$1" bs=1 skip=156 count=1 2>/dev/null)" = g ]; then
        dd if="$1" bs=512 skip=1 count=1 2>/dev/null | tr '\0' '\n' | sed -n 's/^[0-9]* comment=\([0-9a-f]\{40\}\)$/\1/p'
    fi
}

# Checks the tar stream <file> against the pinned digest, size, and commit of <label>, as read from <origin>.
check_stream() {
    actual_sha=$(sha256 "$1")
    actual_size=$(wc -c <"$1" | tr -d ' ')

    if [ "$actual_sha" != "$tar_sha" ] || [ "$actual_size" != "$tar_size" ]; then
        echo "The tar stream of $2 has the SHA-256 $actual_sha and $actual_size bytes," \
            "not the pinned $tar_sha and $tar_size." >&2
        exit 1
    fi

    if [ "$commit" != - ] && [ "$(pax_commit "$1")" != "$commit" ]; then
        echo "The tar stream of $2 names the commit '$(pax_commit "$1")', not the pinned $commit." >&2
        exit 1
    fi
}

# Sets archive to the upstream archive of <label>, checked against its pinned digest.
fetch() {
    if [ -n "${SOURCES_ARCHIVES:-}" ]; then
        archive=$SOURCES_ARCHIVES/$upstream_sha
    else
        archive=$work/upstream
        curl -fsSL --retry 3 --connect-timeout 20 --max-time 900 --output "$archive" "$upstream"
    fi

    actual=$(sha256 "$archive")

    if [ "$actual" != "$upstream_sha" ]; then
        echo "The download of $upstream for $label has the SHA-256 $actual, not the pinned $upstream_sha." >&2
        exit 1
    fi
}

mkdir -p "$directory"
jq -r '
    (.sources | to_entries[] | [.key, .value]),
    (.tools | to_entries[] | .key as $tool | .value | to_entries[] | ["\($tool) \(.key)", .value])
    | [.[0], .[1].upstream, .[1]["upstream-sha256"], (.[1].commit // "-"), .[1]["tar-sha256"],
        (.[1]["tar-bytes"] | tostring), .[1].file]
    | @tsv' "$manifest" >"$work/table"

if [ -n "$(cut -f 7 "$work/table" | sort | uniq -d)" ]; then
    echo "$manifest names a file twice: $(cut -f 7 "$work/table" | sort | uniq -d | tr '\n' ' ')" >&2
    exit 1
fi

total=0

while IFS="$(printf '\t')" read -r label upstream upstream_sha commit tar_sha tar_size file <&3; do
    fetch

    case $(od -An -tx1 -N6 "$archive" | tr -d ' \n') in
        1f8b*)
            gzip -dc "$archive" >"$work/stream.tar"
            check_stream "$work/stream.tar" "$upstream"
            cp "$archive" "$directory/$file"
            how="kept as published"
            ;;
        fd377a585a00)
            xz -dc "$archive" >"$work/stream.tar"
            check_stream "$work/stream.tar" "$upstream"
            gzip -n -9 <"$work/stream.tar" >"$directory/$file"
            how="compressed again from xz"
            ;;
        *)
            echo "The download of $upstream for $label is neither gzip nor xz." >&2
            exit 1
            ;;
    esac

    rm -f "$work/stream.tar" "$work/upstream"
    gzip -dc "$directory/$file" >"$work/stream.tar"
    check_stream "$work/stream.tar" "$file"
    rm -f "$work/stream.tar"

    size=$(wc -c <"$directory/$file" | tr -d ' ')
    total=$((total + size))
    echo "Packed $file for $label, $how: $size bytes, SHA-256 $(sha256 "$directory/$file")."
done 3<"$work/table"

echo "Packed $(wc -l <"$work/table" | tr -d ' ') files, $total bytes, for sources-$(sha256 "$manifest" | cut -c 1-16)."
