#!/bin/sh
# Downloads the binary of the latest SKERNEL release for a platform into a directory as skernel-<platform>, checks it
# against the digest that its release reports, makes it executable, and prints its version. Publish builds with the
# latest release, never with a build of a branch, so that the toolchain, options, and patches are those of a
# developer's machine.
#
# Usage: GH_TOKEN=<token> download-skernel.sh <platform> <directory>
set -eu

platform=$1
directory=$2
asset=skernel-$platform
digest=$(gh api repos/super-kernel-tools/skernel/releases/latest --jq ".assets[] | select(.name == \"$asset\") | .digest")
gh release download --repo super-kernel-tools/skernel --pattern "$asset" --dir "$directory"

if command -v sha256sum >/dev/null 2>&1; then
    actual=$(sha256sum "$directory/$asset" | cut -d ' ' -f 1)
else
    actual=$(shasum -a 256 "$directory/$asset" | cut -d ' ' -f 1)
fi

if [ "sha256:$actual" != "$digest" ]; then
    echo "$asset does not match the digest of its release." >&2
    exit 1
fi

chmod +x "$directory/$asset"
"$directory/$asset" --version
