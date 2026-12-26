#!/bin/sh
# Publishes the repacked archives of one Zig version into the release zig-<version>, which it creates when it is
# missing, apart from the releases of parts and never as the latest, and whose notes it keeps to the table of
# zig/<version>.tsv.
#
# An archive is never replaced or removed. One that the release has already stays when it holds the tar stream of the
# table: when GitHub's digest differs from that of the archive packed now, such as after another gzip, the published
# archive is downloaded and its tar stream checked. The run fails before it uploads anything when the release holds an
# archive with another tar stream or an asset that the table does not name.
#
# Usage: GH_REPO=<owner>/<repository> GH_TOKEN=<token> publish.sh <version> <directory>
set -eu

version=$1
directory=$2
: "${GH_REPO:?Set GH_REPO to the repository that receives the release.}"
table=$(dirname "$0")/$version.tsv
tag=zig-$version
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

sha256() {
    sha256sum "$1" | cut -d ' ' -f 1
}

# Writes the name, the digest, and the size of each asset of the release, separated by tabs.
assets() {
    id=$(gh api "repos/$GH_REPO/releases/tags/$tag" --jq .id)
    gh api --paginate "repos/$GH_REPO/releases/$id/assets?per_page=100" \
        --jq '.[] | [.name, ((.digest // "") | ltrimstr("sha256:")), .size] | @tsv'
}

grep -v '^#' "$table" >"$work/table"

{
    echo "Zig $version for SKERNEL, as \`.tar.gz\` for a machine that cannot unpack \`.tar.xz\`. Each archive holds" \
        "byte for byte the tar stream of the official archive of the same name with \`.tar.xz\`, as" \
        "[ziglang.org](https://ziglang.org/download/) publishes it. Check a download by the SHA-256 and the size of" \
        "its tar stream, after decompressing it and before unpacking it. These archives are never replaced or removed."
    echo
    echo "| Archive | Tar stream SHA-256 | Tar stream bytes | Official \`.tar.xz\` SHA-256 |"
    echo "| --- | --- | --- | --- |"

    while IFS="$(printf '\t')" read -r target archive_sha tar_sha tar_size; do
        echo "| \`zig-$target-$version.tar.gz\` | \`$tar_sha\` | $tar_size | \`$archive_sha\` |"
    done <"$work/table"
} >"$work/notes.md"

if ! gh release view "$tag" >/dev/null 2>&1; then
    gh release create "$tag" --latest=false --title "Zig $version" --notes-file "$work/notes.md"
fi

assets >"$work/published"
cut -f 1 "$work/table" | sed "s/.*/zig-&-$version.tar.gz/" | sort >"$work/named"
cut -f 1 "$work/published" | sort >"$work/names"
failed=false

for name in $(comm -13 "$work/named" "$work/names"); do
    echo "$tag holds $name, which zig/$version.tsv does not name." >&2
    failed=true
done

while IFS="$(printf '\t')" read -r target archive_sha tar_sha tar_size <&3; do
    name=zig-$target-$version.tar.gz
    published=$(awk -F '\t' -v name="$name" '$1 == name { print $2 }' "$work/published")

    if ! grep -qxF "$name" "$work/names"; then
        continue
    fi

    if [ "$published" = "$(sha256 "$directory/$name")" ]; then
        echo "$name is published already."
        continue
    fi

    gh release download "$tag" --pattern "$name" --output "$work/$name" </dev/null
    held=$(gzip -dc "$work/$name" | sha256sum | cut -d ' ' -f 1)
    rm -f "$work/$name"

    if [ "$held" = "$tar_sha" ]; then
        echo "$name is published already, compressed otherwise, with the same tar stream."
    else
        echo "$tag holds $name with a tar stream whose SHA-256 is $held, not $tar_sha." >&2
        failed=true
    fi
done 3<"$work/table"

if [ "$failed" = true ]; then
    echo "Nothing was uploaded to $tag." >&2
    exit 1
fi

# gh would read the list that the loop reads, so it reads nothing. Without --clobber it refuses an existing name.
comm -23 "$work/named" "$work/names" >"$work/missing"

while read -r name; do
    gh release upload "$tag" "$directory/$name" </dev/null
done <"$work/missing"

assets >"$work/published"

while read -r name; do
    uploaded=$(awk -F '\t' -v name="$name" '$1 == name { print $2 }' "$work/published")

    if [ "$uploaded" != "$(sha256 "$directory/$name")" ]; then
        echo "GitHub reports the digest $uploaded for $name, which was packed with $(sha256 "$directory/$name")." >&2
        exit 1
    fi

    echo "Published $name."
done <"$work/missing"

if [ "$(gh release view "$tag" --json body --jq .body)" != "$(cat "$work/notes.md")" ]; then
    gh release edit "$tag" --notes-file "$work/notes.md"
    echo "Wrote the notes of $tag."
fi
