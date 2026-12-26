#!/bin/sh
# Lists what decides which parts SKERNEL builds, one per line: the content of the workflow Publish and of its scripts,
# the latest SKERNEL release, the latest release of every supported PHP branch, and the stable PECL releases of the
# extensions whose version SKERNEL selects. A scheduled run builds only when the list differs from the one published
# last, so a commit that changes nothing of the process, such as one to a README or to another workflow, builds
# nothing. Git's object names of the workflow and of the scripts' tree need no history, so a shallow checkout serves.
#
# Usage: GH_TOKEN=<token> list-inputs.sh
set -eu

echo "process $(git rev-parse HEAD:.github/workflows/publish.yml HEAD:scripts | paste -sd ' ' -)"
echo "skernel $(gh api repos/super-kernel-tools/skernel/releases/latest --jq .tag_name)"
curl -fsSL --retry 3 https://www.php.net/releases/active.php | jq -r '.. | objects | .version? // empty' |
    sort -u | sed 's/^/php /'

for extension in redis swoole; do
    curl -fsSL --retry 3 "https://pecl.php.net/rest/r/$extension/allreleases.xml" |
        grep -o '<v>[^<]*</v><s>stable</s>' | sed "s/<v>\([^<]*\)<.*/$extension \1/" | sort -u
done
