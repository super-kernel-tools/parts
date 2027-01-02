#!/bin/sh
# Keeps the sources that depend on the PHP version or on the selected PECL releases in two releases that only grow,
# each created when it is missing, apart from the releases of parts and never as the latest: sources-php-src holds
# php.net's own php-<version>.tar.gz of each PHP release, byte for byte, and sources-pecl PECL's <ext>-<version>.tgz of
# each release of an extension, as PECL served it when it was first mirrored.
#
# Of the releases that the given list names, as pin-pecl-releases.php --all prints them, an archive that its release
# holds already is not downloaded again. Any other is downloaded into the directory, unless it is there already, and
# checked: a PHP archive against the SHA-256 that php.net's release index publishes for that file, and a PECL archive as
# a gzip tar that holds package.xml and <ext>-<version>/ alone, since PECL publishes no digest. With --publish the
# archives are then uploaded and, last, the index.json of each release, the one asset that is replaced: every archive
# of the release with its name, version, file, SHA-256, and size as GitHub reports them, and the day in UTC when it was
# first mirrored. Without --publish nothing is written to GitHub.
#
# An archive is never replaced or removed. Nothing is uploaded when a check fails, when a held PHP archive that the list
# names differs from php.net's digest, when index.json records another digest or size for an archive than the release
# holds, or names one that it lacks, or when the release holds an asset that is no archive of it. A download that
# differs from the digest that index.json records for it, and a held archive that differs from the one in the
# directory, such as one that another run mirrored first, are reported; the archive first mirrored stays. A held archive
# that index.json lacks, as after a run that stopped before writing it, is indexed with the day when it was uploaded.
#
# Usage: GH_REPO=<owner>/<repository> GH_TOKEN=<token> mirror-sources.sh [--publish] <releases> <directory>
set -eu

publish=false

if [ "${1:-}" = --publish ]; then
    publish=true
    shift
fi

if [ $# -ne 2 ]; then
    echo "Usage: GH_REPO=<owner>/<repository> GH_TOKEN=<token> mirror-sources.sh [--publish] <releases> <directory>" >&2
    exit 2
fi

releases=$1
directory=$2
: "${GH_REPO:?Set GH_REPO to the repository that holds the releases.}"
tab=$(printf '\t')
today=$(date -u +%Y-%m-%d)
failed=false
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$directory" "$work/sources-php-src" "$work/sources-pecl"

sha256() {
    sha256sum "$1" | cut -d ' ' -f 1
}

error() {
    echo "$*" >&2
    failed=true
}

# Prints field <n> of the first line of the file <table> whose field <k> is <value>, or nothing.
field() {
    awk -F '\t' -v k="$2" -v value="$3" -v n="$4" '$k == value { print $n; exit }' "$1"
}

# The SHA-256 that php.net's release index publishes for php-<version>.tar.gz, or nothing.
php_net_sha256() {
    curl -fsSL --retry 3 "https://www.php.net/releases/index.php?json&version=$1" |
        jq -r --arg file "php-$1.tar.gz" '.source[]? | select(.filename == $file) | .sha256'
}

# The name and the version of an archive of the release <tag>, separated by a tab, or nothing.
archive() {
    case "$1" in
        sources-php-src) printf '%s\n' "$2" | sed -n 's/^\(php\)-\([0-9][0-9A-Za-z.]*\)\.tar\.gz$/\1\t\2/p' ;;
        sources-pecl) printf '%s\n' "$2" | sed -n 's/^\([a-z0-9_]*\)-\([0-9][0-9A-Za-z.]*\)\.tgz$/\1\t\2/p' ;;
    esac
}

# Checks the downloaded archive <path> of release <tag> as <name> <version>; a failure is reported.
check() {
    case "$1" in
        sources-php-src)
            expected=$(php_net_sha256 "$3")

            if [ -z "$expected" ]; then
                error "php.net's release index publishes no SHA-256 for php-$3.tar.gz."
            elif [ "$(sha256 "$4")" != "$expected" ]; then
                error "The download of php-$3.tar.gz has the SHA-256 $(sha256 "$4"), not $expected, which php.net" \
                    "publishes."
            fi
            ;;
        sources-pecl)
            if ! tar -tzf "$4" >"$work/members" 2>/dev/null; then
                error "The download of $2-$3.tgz is no gzip tar."
            elif ! awk -v prefix="$2-$3/" '$0 == "package.xml" { found = 1; next } index($0, prefix) != 1 { exit 1 }
                END { exit !found }' "$work/members"; then
                error "The download of $2-$3.tgz holds more or less than package.xml and $2-$3/."
            fi
            ;;
    esac
}

# The list names each release as <name> <version>: php for PHP, or a PECL extension.
while read -r name version rest; do
    case "$name" in
        '') continue ;;
        php) tag=sources-php-src file=php-$version.tar.gz url=https://www.php.net/distributions/php-$version.tar.gz ;;
        *) tag=sources-pecl file=$name-$version.tgz url=https://pecl.php.net/get/$name-$version.tgz ;;
    esac

    if [ -n "$rest" ] || [ "$(archive "$tag" "$file")" != "$name$tab$version" ]; then
        echo "$releases names '$name $version $rest', which is no release of PHP or of a PECL extension." >&2
        exit 1
    fi

    printf '%s\t%s\t%s\t%s\n' "$name" "$version" "$file" "$url" >>"$work/$tag/wanted"
done <"$releases"

for tag in sources-php-src sources-pecl; do
    dir=$work/$tag
    touch "$dir/wanted"
    sort -u -o "$dir/wanted" "$dir/wanted"
    : >"$dir/published"
    : >"$dir/entries"
    : >"$dir/adopted"
    : >"$dir/appended"

    # What the release holds: each asset's name, SHA-256, size, and day of upload, and the archives of its index.
    if gh release view "$tag" >/dev/null 2>&1; then
        touch "$dir/exists"
        id=$(gh api "repos/$GH_REPO/releases/tags/$tag" --jq .id)
        gh api --paginate "repos/$GH_REPO/releases/$id/assets?per_page=100" \
            --jq '.[] | [.name, ((.digest // "") | ltrimstr("sha256:")), .size, .created_at[0:10]] | @tsv' \
            >"$dir/published"
    fi

    if [ -n "$(field "$dir/published" 1 index.json 1)" ]; then
        gh release download "$tag" --pattern index.json --output "$dir/current.json" </dev/null
        jq -r '.files[] | [.name, .version, .file, .sha256, (.size | tostring), .mirrored] | @tsv' \
            "$dir/current.json" >"$dir/entries"
    fi

    # Each asset is an archive of the release that its index records as held, or the index itself.
    while IFS=$tab read -r asset sha size created; do
        if [ "$asset" = index.json ]; then
            continue
        fi

        parsed=$(archive "$tag" "$asset")

        if [ -z "$parsed" ]; then
            error "$tag holds $asset, which is no archive of it."
        elif [ -z "$sha" ]; then
            error "GitHub reports no digest for $asset of $tag."
        elif [ -z "$(field "$dir/entries" 3 "$asset" 3)" ]; then
            printf '%s\t%s\t%s\t%s\t%s\n' "$parsed" "$asset" "$sha" "$size" "$created" >>"$dir/adopted"
            echo "$tag holds $asset, which its index.json lacks; it is indexed as first mirrored on $created."
        elif [ "$(field "$dir/entries" 3 "$asset" 4)" != "$sha" ] \
            || [ "$(field "$dir/entries" 3 "$asset" 5)" != "$size" ]; then
            error "index.json of $tag records $asset with the SHA-256 $(field "$dir/entries" 3 "$asset" 4) and" \
                "$(field "$dir/entries" 3 "$asset" 5) bytes, but the release holds it with $sha and $size bytes."
        fi
    done <"$dir/published"

    while IFS=$tab read -r _ _ file _; do
        if [ -z "$(field "$dir/published" 1 "$file" 1)" ]; then
            error "index.json of $tag names $file, which the release does not hold."
        fi
    done <"$dir/entries"

    # Each archive that the list names and the release lacks is downloaded, unless the directory holds it, and checked.
    while IFS=$tab read -r name version file url; do
        held=$(field "$dir/published" 1 "$file" 2)

        if [ -n "$held" ]; then
            if [ "$tag" = sources-php-src ] && [ "$held" != "$(php_net_sha256 "$version")" ]; then
                error "$tag holds $file with the SHA-256 $held, not the one that php.net publishes."
            elif [ -f "$directory/$file" ] && [ "$(sha256 "$directory/$file")" != "$held" ]; then
                echo "$directory/$file has the SHA-256 $(sha256 "$directory/$file"), but $tag holds $file with" \
                    "$held, which stays as first mirrored." >&2
            else
                echo "$file is mirrored already."
            fi

            continue
        fi

        if [ ! -f "$directory/$file" ]; then
            if ! curl -fsSL --retry 3 --output "$directory/$file.part" "$url"; then
                error "$url could not be downloaded."
                continue
            fi

            mv "$directory/$file.part" "$directory/$file"
        fi

        check "$tag" "$name" "$version" "$directory/$file"
        recorded=$(field "$dir/entries" 3 "$file" 4)

        if [ -n "$recorded" ] && [ "$(sha256 "$directory/$file")" != "$recorded" ]; then
            echo "The download of $file has the SHA-256 $(sha256 "$directory/$file"), but index.json of $tag records" \
                "$recorded as first mirrored." >&2
        fi

        printf '%s\t%s\t%s\n' "$name" "$version" "$file" >>"$dir/appended"
    done <"$dir/wanted"
done

if [ "$failed" = true ]; then
    echo "Nothing was mirrored." >&2
    exit 1
fi

for tag in sources-php-src sources-pecl; do
    dir=$work/$tag

    if [ "$publish" = false ]; then
        while IFS=$tab read -r name version file; do
            echo "$file is checked: $(sha256 "$directory/$file"), $(wc -c <"$directory/$file" | tr -d ' ') bytes."
        done <"$dir/appended"

        continue
    fi

    if [ ! -s "$dir/appended" ] && [ ! -s "$dir/adopted" ]; then
        echo "$tag is current."
        continue
    fi

    if [ ! -e "$dir/exists" ]; then
        case "$tag" in
            sources-php-src)
                title="PHP sources"
                notes="php.net's source archives of PHP, \`php-<version>.tar.gz\`, byte for byte, for each PHP release"
                notes="$notes within SuperKernel's range since this release was created, each checked against the"
                notes="$notes SHA-256 that php.net's release index publishes for it before it was added."
                ;;
            sources-pecl)
                title="PECL sources"
                notes="PECL's archives \`<extension>-<version>.tgz\` of each stable release of \`swoole\` and \`redis\`"
                notes="$notes within SuperKernel's ranges since this release was created, as PECL served them when"
                notes="$notes they were first mirrored. PECL publishes no digest, so the SHA-256 that \`index.json\`"
                notes="$notes records is the one of the archive as first mirrored."
                ;;
        esac

        notes="$notes \`index.json\` lists each archive's name, version, file, SHA-256, and size, and the day when it"
        notes="$notes was first mirrored. An archive is never replaced or removed; only \`index.json\` is replaced when"
        notes="$notes an archive is added. SKERNEL does not read this release as a set of parts."
        gh release create "$tag" --latest=false --title "$title" --notes "$notes"
    fi

    # gh would read the list that the loop reads, so it reads nothing. Without --clobber it refuses an existing name.
    while IFS=$tab read -r name version file; do
        gh release upload "$tag" "$directory/$file" </dev/null
    done <"$dir/appended"

    id=$(gh api "repos/$GH_REPO/releases/tags/$tag" --jq .id)
    gh api --paginate "repos/$GH_REPO/releases/$id/assets?per_page=100" \
        --jq '.[] | [.name, ((.digest // "") | ltrimstr("sha256:")), .size, .created_at[0:10]] | @tsv' \
        >"$dir/published"
    cp "$dir/entries" "$dir/next"
    cat "$dir/adopted" >>"$dir/next"

    while IFS=$tab read -r name version file; do
        sha=$(field "$dir/published" 1 "$file" 2)

        if [ "$sha" != "$(sha256 "$directory/$file")" ]; then
            echo "GitHub reports the digest $sha for $file of $tag, which was downloaded with" \
                "$(sha256 "$directory/$file"); index.json was not written." >&2
            exit 1
        fi

        printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$name" "$version" "$file" "$sha" "$(field "$dir/published" 1 "$file" 3)" \
            "$today" >>"$dir/next"
        echo "Mirrored $file into $tag."
    done <"$dir/appended"

    # The index lists every archive by name and then by version.
    sort -t "$tab" -k 1,1 -k 2,2V "$dir/next" | jq -R -s '
        split("\n") | map(select(. != "") | split("\t")
            | {name: .[0], version: .[1], file: .[2], sha256: .[3], size: (.[4] | tonumber), mirrored: .[5]})
        | {format: 1, files: .}' >"$dir/index.json"

    if [ -e "$dir/current.json" ]; then
        gh release upload "$tag" "$dir/index.json" --clobber </dev/null
    else
        gh release upload "$tag" "$dir/index.json" </dev/null
    fi

    echo "Wrote index.json of $tag."
done
