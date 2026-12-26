#!/bin/sh
# Lets SKERNEL build PHP with every offered extension, which keeps the objects of the build as a set of parts in the
# SKERNEL home, with the PECL releases that the given inputs of list-inputs.sh name. It leaves the project that
# `skernel new` created beside it, and composer/semver for pin-pecl-releases.php, for the checks.
#
# Usage: SKERNEL_HOME=<directory> build-parts.sh <skernel-binary> <platform> <work-directory> <inputs>
set -eu

skernel=$1
platform=$2
work=$3
inputs=$4
: "${SKERNEL_HOME:?Set SKERNEL_HOME to the directory that receives the parts.}"
scripts=$(cd "$(dirname "$0")" && pwd)

if [ -e "$SKERNEL_HOME/parts" ]; then
    echo "$SKERNEL_HOME already holds parts; a set is built in an empty home." >&2
    exit 1
fi

mkdir -p "$work"
"$skernel" new -n "$work/new"
cp -R "$work/new" "$work/all"

# super-kernel/redis brings the version ranges of swoole and redis that a SuperKernel project requires, so that the set
# has the versions that SKERNEL selects for such a project. It comes last: Composer would take a requirement that
# follows a bare package name for that package's version.
requirements=$(sh "$scripts/extensions.sh" "$platform" | sed 's/^\(.*\)$/ext-\1:*/')
# shellcheck disable=SC2086 # Each requirement is a word of its own.
composer require $requirements super-kernel/redis --working-dir="$work/all" --no-interaction --no-progress \
    --ignore-platform-reqs

# The project requires the releases of swoole and redis that the inputs name. A runner can see an older listing of
# PECL than the inputs did, for hours after a release; SKERNEL then fails instead of building the older release, so the
# run records no inputs and the next one tries again.
mkdir "$work/semver"
composer require composer/semver:^3.4 --working-dir="$work/semver" --no-interaction --no-progress --quiet
releases=$(php "$scripts/pin-pecl-releases.php" "$work/semver/vendor/autoload.php" "$inputs" "$work/all")

if [ -n "$releases" ]; then
    # shellcheck disable=SC2086 # Each requirement is an argument of its own.
    composer require $releases --working-dir="$work/all" --no-interaction --no-progress --ignore-platform-reqs
fi

printf '{"prebuilt": false}\n' >"$work/all/skernel.json"
"$skernel" php -d "$work/all" -- -m

sets=$(find "$SKERNEL_HOME/parts" -name index.json 2>/dev/null | wc -l | tr -d ' ')

if [ "$sets" != 1 ]; then
    echo "The build kept $sets sets of parts instead of one." >&2
    exit 1
fi

echo "Built the parts in $(dirname "$(find "$SKERNEL_HOME/parts" -name index.json)")."
