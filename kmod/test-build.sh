#!/usr/bin/env bash
# Fedora build test. Do not install or load the resulting module.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
kernel=${1:-$(uname -r)}
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export NCT_TOOLCHAIN="$work/cache" NCT_OUT="$work/out"

module=$("$here/build.sh" "$kernel")
[[ -s $module && $(modinfo -F name "$module") == nct6687_rs ]]
[[ $(modinfo -F vermagic "$module") == "$kernel "* ]]

# A bad cached package must fail before it reaches rpm2cpio, even offline.
packages=("$NCT_TOOLCHAIN"/*.rpm)
[[ ${#packages[@]} == 1 && -s ${packages[0]} ]]
truncate -s -16 "${packages[0]}"
mkdir "$work/bin"
printf '#!/bin/sh\ntouch "$NCT_TOOLCHAIN/extracted"\nexit 1\n' > "$work/bin/rpm2cpio"
chmod +x "$work/bin/rpm2cpio"
if PATH="$work/bin:$PATH" "$here/build.sh" "$kernel"; then
    echo "accepted a corrupt cached RPM" >&2
    exit 1
fi
[[ ! -e $NCT_TOOLCHAIN/extracted ]]
echo "Built the module for $kernel and rejected a corrupt package before extraction."
