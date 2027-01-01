#!/bin/sh
# Publishes the packed archives of sources/manifest.json into the release sources-<digest>, where <digest> is the first
# 16 hex characters of the manifest's SHA-256, which it creates when it is missing, apart from the releases of parts and
# never as the latest, with notes that list each archive and its pins. Then it uploads manifest.json unchanged and, last,
# index.json: each archive's name, SHA-256, and size as GitHub reports them. A release that holds index.json is thus
# complete.
#
# An asset is never replaced or removed. An archive that the release has already stays when it holds the pinned tar
# stream: when GitHub's digest differs from that of the archive packed now, such as after another gzip, the published
# archive is downloaded and its tar stream checked. The run fails before it uploads anything when the release holds an
# archive with another tar stream, a manifest.json or an index.json with other bytes, or an asset that it does not name.
#
# Usage: GH_REPO=<owner>/<repository> GH_TOKEN=<token> publish.sh <directory>
set -eu

directory=$1
: "${GH_REPO:?Set GH_REPO to the repository that receives the release.}"
manifest=$(dirname "$0")/manifest.json
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

sha256() {
    sha256sum "$1" | cut -d ' ' -f 1
}

digest=$(sha256 "$manifest" | cut -c 1-16)
tag=sources-$digest

# Writes the name, the digest, and the size of each asset of the release, separated by tabs.
assets() {
    id=$(gh api "repos/$GH_REPO/releases/tags/$tag" --jq .id)
    gh api --paginate "repos/$GH_REPO/releases/$id/assets?per_page=100" \
        --jq '.[] | [.name, ((.digest // "") | ltrimstr("sha256:")), .size] | @tsv'
}

# The digest that GitHub reports for the asset <name>, or nothing.
published() {
    awk -F '\t' -v name="$1" '$1 == name { print $2 }' "$work/published"
}

jq -r '
    (.sources | to_entries[] | [.key, .value]),
    (.tools | to_entries[] | .key as $tool | .value | to_entries[] | ["\($tool) \(.key)", .value])
    | [.[1].file, .[1]["tar-sha256"], (.[1]["tar-bytes"] | tostring), .[0], .[1].version]
    | @tsv' "$manifest" >"$work/table"

{
    echo "The sources of SKERNEL's recipe manifest \`$digest\`: every source of a build of PHP that depends neither on" \
        "the PHP version nor on the selected PECL releases, and static-php-cli's \`pkg-config\` for each platform, as" \
        "\`.tar.gz\`. An upstream \`.tar.gz\` or \`.tgz\` is kept byte for byte; an upstream \`.tar.xz\` is" \
        "decompressed and compressed again with \`gzip -n -9\`. \`manifest.json\` is the manifest itself, whose" \
        "SHA-256 starts with \`$digest\`; it pins each archive's upstream and the SHA-256 and the size of its tar" \
        "stream. \`index.json\` lists each archive's SHA-256 and size. Check a download by its tar stream, after" \
        "decompressing it and before unpacking it. These assets are never replaced or removed."
    echo
    echo "| Archive | Source | Version | Tar stream SHA-256 | Tar stream bytes |"
    echo "| --- | --- | --- | --- | --- |"

    while IFS="$(printf '\t')" read -r file tar_sha tar_size label version; do
        echo "| \`$file\` | $label | \`$version\` | \`$tar_sha\` | $tar_size |"
    done <"$work/table"
} >"$work/notes.md"

if ! gh release view "$tag" >/dev/null 2>&1; then
    gh release create "$tag" --latest=false --title "Sources $digest" --notes-file "$work/notes.md"
fi

assets >"$work/published"
{
    cut -f 1 "$work/table"
    echo manifest.json
    echo index.json
} | sort >"$work/named"
cut -f 1 "$work/published" | sort >"$work/names"
failed=false

for name in $(comm -13 "$work/named" "$work/names"); do
    echo "$tag holds $name, which $manifest does not name." >&2
    failed=true
done

while IFS="$(printf '\t')" read -r file tar_sha tar_size label version <&3; do
    if ! grep -qxF "$file" "$work/names"; then
        continue
    fi

    if [ "$(published "$file")" = "$(sha256 "$directory/$file")" ]; then
        echo "$file is published already."
        continue
    fi

    gh release download "$tag" --pattern "$file" --output "$work/$file" </dev/null
    held=$(gzip -dc "$work/$file" | sha256sum | cut -d ' ' -f 1)
    rm -f "$work/$file"

    if [ "$held" = "$tar_sha" ]; then
        echo "$file is published already, compressed otherwise, with the same tar stream."
    else
        echo "$tag holds $file with a tar stream whose SHA-256 is $held, not $tar_sha." >&2
        failed=true
    fi
done 3<"$work/table"

if grep -qxF manifest.json "$work/names" && [ "$(published manifest.json)" != "$(sha256 "$manifest")" ]; then
    echo "$tag holds a manifest.json whose SHA-256 is $(published manifest.json), not $(sha256 "$manifest")." >&2
    failed=true
fi

if [ "$failed" = true ]; then
    echo "Nothing was uploaded to $tag." >&2
    exit 1
fi

# gh would read the list that the loop reads, so it reads nothing. Without --clobber it refuses an existing name.
cut -f 1 "$work/table" | sort | comm -23 - "$work/names" >"$work/missing"

while read -r name; do
    gh release upload "$tag" "$directory/$name" </dev/null
done <"$work/missing"

if ! grep -qxF manifest.json "$work/names"; then
    gh release upload "$tag" "$manifest" </dev/null
fi

assets >"$work/published"

while read -r name; do
    if [ "$(published "$name")" != "$(sha256 "$directory/$name")" ]; then
        echo "GitHub reports the digest $(published "$name") for $name, which was packed with" \
            "$(sha256 "$directory/$name")." >&2
        exit 1
    fi

    echo "Published $name."
done <"$work/missing"

if [ "$(published manifest.json)" != "$(sha256 "$manifest")" ]; then
    echo "GitHub reports the digest $(published manifest.json) for manifest.json, not $(sha256 "$manifest")." >&2
    exit 1
fi

if ! grep -qxF manifest.json "$work/names"; then
    echo "Published manifest.json."
fi

# The index lists the archives in the manifest's order, with the digest and the size that GitHub reports for each.
cut -f 1 "$work/table" >"$work/files"
jq -R -s --arg manifest "$digest" --rawfile files "$work/files" '
    (split("\n") | map(select(. != "") | split("\t") | {key: .[0], value: {sha256: .[1], size: (.[2] | tonumber)}})
        | from_entries) as $published
    | {format: 1, manifest: $manifest,
        files: [$files | split("\n")[] | select(. != "") | {name: .} + $published[.]]}' \
    "$work/published" >"$work/index.json"

if jq -e '.files[] | select(.sha256 == null or .sha256 == "" or .size == null)' "$work/index.json" >/dev/null; then
    echo "GitHub reports no digest or size for an archive of $tag; index.json was not written." >&2
    exit 1
fi

if grep -qxF index.json "$work/names"; then
    gh release download "$tag" --pattern index.json --output "$work/current.json" </dev/null

    if ! cmp -s "$work/current.json" "$work/index.json"; then
        echo "$tag holds an index.json with other content, which is never replaced." >&2
        exit 1
    fi

    echo "index.json is published already."
else
    gh release upload "$tag" "$work/index.json" </dev/null
    echo "Published index.json."
fi

if [ "$(gh release view "$tag" --json body --jq .body)" != "$(cat "$work/notes.md")" ]; then
    gh release edit "$tag" --notes-file "$work/notes.md"
    echo "Wrote the notes of $tag."
fi
