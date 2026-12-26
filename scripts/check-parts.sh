#!/bin/sh
# Checks the set of parts that build-parts.sh kept before it is published. SKERNEL links PHP from the set, as it does on
# a developer's machine, for every offered extension together, for each one alone, and for the projects that
# `skernel new` creates, and each PHP runs. The runtime that the build produced is removed first, so that every
# runtime of the checks has to be linked; one that SKERNEL builds instead fails the check.
#
# Usage: SKERNEL_HOME=<directory> check-parts.sh <skernel-binary> <platform> <work-directory>
set -eu

skernel=$1
platform=$2
work=$3
: "${SKERNEL_HOME:?Set SKERNEL_HOME to the directory that holds the parts.}"
scripts=$(cd "$(dirname "$0")" && pwd)

sets=$(find "$SKERNEL_HOME/parts" -name index.json 2>/dev/null | wc -l | tr -d ' ')

if [ "$sets" != 1 ]; then
    echo "The home holds $sets sets of parts instead of the one to check." >&2
    exit 1
fi

index=$(find "$SKERNEL_HOME/parts" -name index.json)

# The tests of the projects that `skernel new` creates run SKERNEL by its name, as a developer has it on the path, so
# the SKERNEL under check comes first on the path under that name.
mkdir -p "$work/bin"
ln -sf "$(cd "$(dirname "$skernel")" && pwd)/$(basename "$skernel")" "$work/bin/skernel"
PATH="$work/bin:$PATH"
export PATH

# Lists the runtimes in the SKERNEL home with the word "linked" or "built" before each.
runtimes() {
    for manifest in "$SKERNEL_HOME"/runtimes/*/php-*/*/manifest.json; do
        [ -f "$manifest" ] || continue

        if grep -q '"parts"' "$manifest"; then
            echo "linked $(dirname "$manifest")"
        else
            echo "built $(dirname "$manifest")"
        fi
    done
}

# Fails when SKERNEL built a runtime instead of linking it from the parts.
assert_linked() {
    built=$(runtimes | sed -n 's/^built //p')

    if [ -n "$built" ]; then
        echo "SKERNEL built $built instead of linking it from the parts." >&2
        exit 1
    fi
}

# A program linked on macOS may name only the system's libraries: the parts carry no other, and a Mac without
# Homebrew has none in /usr/local or /opt/homebrew.
assert_system_libraries() {
    if [ "$(uname -s)" != Darwin ]; then
        return
    fi

    for program in $(runtimes | sed -n 's/^linked //p' | sed 's/$/\/php/; p; s/\/php$/\/micro.sfx/'); do
        foreign=$(otool -L "$program" | tail -n +2 | awk '{print $1}' |
            grep -v -E '^(/usr/lib/|/System/Library/)' || true)

        if [ -n "$foreign" ]; then
            echo "$program names libraries outside the system: $foreign" >&2
            exit 1
        fi
    done
}

# Removes the linked runtimes, which are not published and would fill the runner's disk.
remove_linked() {
    runtimes | sed -n 's/^linked //p' | while read -r directory; do
        rm -rf "$directory"
    done
}

runtimes | sed -n 's/^built //p' | while read -r directory; do
    rm -rf "$directory"
done

# Every extension together, in the project that build-parts.sh built, as a script and as a packaged application.
# shellcheck disable=SC2046 # Each extension is an argument of its own.
"$skernel" php -d "$work/all" -- -d opcache.enable_cli=1 "$scripts/check.php" $(sh "$scripts/extensions.sh" "$platform")
printf '{"prebuilt": false, "package": {"output": "%s"}}\n' "$work/all-binary" >"$work/all/skernel.json"
"$skernel" package -d "$work/all"
env -i "$work/all-binary" list >/dev/null
assert_linked
assert_system_libraries
remove_linked
echo "Linked every extension together."

# Each extension alone, at the version that the set has, in a project that requires nothing else.
for extension in $(sh "$scripts/extensions.sh" "$platform"); do
    project="$work/alone/$extension"
    mkdir -p "$project"
    php "$scripts/alone.php" "$index" "$work/new" "$extension" >"$project/composer.json"
    composer install --working-dir="$project" --no-interaction --no-progress --ignore-platform-reqs --quiet
    printf '{"prebuilt": false}\n' >"$project/skernel.json"
    "$skernel" php -d "$project" -- -d opcache.enable_cli=1 "$scripts/check.php" "$extension"
    assert_linked
    remove_linked
done

echo "Linked each extension alone."

# The projects that `skernel new` creates, alone and with the packages that add extensions, tested and packaged. Each
# requires the releases of swoole and redis that the set has, as the set was built with them.
jq -r '.extensions | "redis \(.redis)", "swoole \(.swoole)"' "$index" >"$work/set-releases.txt"

for packages in '' super-kernel/redis super-kernel/mysql 'super-kernel/redis super-kernel/mysql'; do
    name=app$(printf '%s' "$packages" | sed 's/super-kernel\//-/g; s/ //g')
    cp -R "$work/new" "$work/$name"

    if [ -n "$packages" ]; then
        # shellcheck disable=SC2086 # Each package is an argument of its own.
        composer require $packages --working-dir="$work/$name" --no-interaction --no-progress --ignore-platform-reqs
    fi

    releases=$(php "$scripts/pin-pecl-releases.php" "$work/semver/vendor/autoload.php" "$work/set-releases.txt" \
        "$work/$name")

    if [ -n "$releases" ]; then
        # shellcheck disable=SC2086 # Each requirement is an argument of its own.
        composer require $releases --working-dir="$work/$name" --no-interaction --no-progress --ignore-platform-reqs
    fi

    printf '{"prebuilt": false, "package": {"output": "%s"}}\n' "$work/$name-binary" >"$work/$name/skernel.json"
    "$skernel" test -d "$work/$name"
    "$skernel" package -d "$work/$name"
    env -i "$work/$name-binary" list >/dev/null
    assert_linked
    remove_linked
    echo "Linked, tested, and packaged $name."
done
