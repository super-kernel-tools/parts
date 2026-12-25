#!/bin/sh
# Publishes each packed set into the release of its PHP version and recipe, which it creates when it is missing.
#
# An archive is never replaced or removed: one whose name the release has holds the same files, so it stays, and the
# index names it with the digest that GitHub reports for it. The index of a platform goes last, once every archive that
# it names is there, and replaces the previous index, whose archives stay for a reader that read it. A run that would
# take a release past GitHub's 1000 assets fails before it uploads anything.
#
# Usage: GH_REPO=<owner>/<repository> GH_TOKEN=<token> publish-parts.sh <directory>
set -eu

directory=$1
: "${GH_REPO:?Set GH_REPO to the repository that receives the parts.}"
work=$(mktemp -d)

# Writes the name, the digest, and the size of each asset of a release, separated by tabs.
assets() {
    id=$(gh api "repos/$GH_REPO/releases/tags/$1" --jq .id)
    gh api --paginate "repos/$GH_REPO/releases/$id/assets?per_page=100" \
        --jq '.[] | [.name, ((.digest // "") | ltrimstr("sha256:")), .size] | @tsv'
}

for index in "$directory"/*.json; do
    platform=$(basename "$index" .json)
    php=$(jq -r .php "$index")
    recipe=$(jq -r .recipe "$index")
    tag="php-$php-$recipe"

    if ! gh release view "$tag" >/dev/null 2>&1; then
        gh release create "$tag" --latest=false --title "PHP $php, recipe $recipe" \
            --notes "The parts of PHP $php that SKERNEL builds with the recipe $recipe, for each platform."
    fi

    assets "$tag" >"$work/published"
    jq -r '.archives[].name' "$index" | sort >"$work/named"
    cut -f 1 "$work/published" | sort >"$work/names"
    comm -23 "$work/named" "$work/names" >"$work/missing"
    total=$(($(wc -l <"$work/names") + $(wc -l <"$work/missing") + 1))

    if [ "$total" -gt 1000 ]; then
        echo "$tag would hold $total assets, more than GitHub allows." >&2
        exit 1
    fi

    # gh would read the list that the loop reads, so it reads nothing.
    while read -r name; do
        gh release upload "$tag" "$directory/$name" </dev/null
    done <"$work/missing"

    # The index takes the digest and the size that GitHub reports for each archive, which for an archive that was
    # there already differ from those of the archive packed now, since an archive records when its files were made.
    assets "$tag" >"$work/published"
    jq -R -s 'split("\n") | map(select(. != "") | split("\t"))
        | map({key: .[0], value: {sha256: .[1], size: (.[2] | tonumber)}}) | from_entries' \
        "$work/published" >"$work/digests.json"

    while read -r name; do
        packed=$(jq -r --arg name "$name" '.archives[] | select(.name == $name) | .sha256' "$index")
        uploaded=$(jq -r --arg name "$name" '.[$name].sha256' "$work/digests.json")

        if [ "$packed" != "$uploaded" ]; then
            echo "GitHub reports the digest $uploaded for $name, which was packed with $packed." >&2
            exit 1
        fi
    done <"$work/missing"

    jq --slurpfile published "$work/digests.json" \
        '.archives |= map_values(. + $published[0][.name])' "$index" >"$work/$platform.json"

    jq -S . "$work/$platform.json" >"$work/next.json"
    rm -f "$work/current.json"

    if gh release download "$tag" --pattern "$platform.json" --output "$work/current.json" 2>/dev/null \
        && jq -S . "$work/current.json" | cmp -s - "$work/next.json"; then
        echo "The parts of PHP $php for $platform with the recipe $recipe are published already."
        continue
    fi

    gh release upload "$tag" "$work/$platform.json" --clobber
    new=$(wc -l <"$work/missing" | tr -d ' ')
    echo "Published the parts of PHP $php for $platform with the recipe $recipe; $new of their archives were new."
done
