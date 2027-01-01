#!/bin/sh
# Creates the project whose PHP a set of parts holds: in <work-directory>/new the project that `skernel new` creates,
# and in <work-directory>/all that project requiring every extension offered for the platform and super-kernel/redis.
# It installs composer/semver for pin-pecl-releases.php in <work-directory>/semver. build-parts.sh builds the PHP of
# the second project, and the releases that it accepts decide which sources mirror-sources.sh keeps.
#
# Usage: create-project.sh <skernel-binary> <platform> <work-directory>
set -eu

skernel=$1
platform=$2
work=$3
scripts=$(cd "$(dirname "$0")" && pwd)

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

mkdir "$work/semver"
composer require composer/semver:^3.4 --working-dir="$work/semver" --no-interaction --no-progress --quiet
