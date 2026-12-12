#!/usr/bin/env bash
# Builds nct6687_rs.ko for a kernel (default: the running one) with the exact Fedora rustc that
# built that kernel, extracted privately into $NCT_TOOLCHAIN (nothing is installed system-wide).
# Prints the path of the built module.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
kver=${1:-$(uname -r)}
kdir=/usr/src/kernels/$kver
[[ -d $kdir/rust ]] || { echo "kernel-devel for $kver (with Rust metadata) is not installed" >&2; exit 1; }
want=$(sed -n 's/^CONFIG_RUSTC_VERSION_TEXT="\(.*\)"$/\1/p' "$kdir/.config")
nvr=$(sed -n 's/.*(Fedora \([^)]*\))$/\1/p' <<<"$want")          # e.g. 1.97.1-1.fc44
if [[ ! $nvr =~ ^([0-9]+\.[0-9]+\.[0-9]+)-([0-9.]+\.fc([0-9]+)(\.[0-9]+)*)$ ]]; then
    echo "cannot parse the kernel's Fedora rustc version: $want" >&2
    exit 1
fi
ver=${BASH_REMATCH[1]} rel=${BASH_REMATCH[2]} fedora=${BASH_REMATCH[3]}
cache=${NCT_TOOLCHAIN:-$here/../toolchain}
mkdir -p "$cache"
cache=$(cd "$cache" && pwd)
work=$(mktemp -d "$cache/.build.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT

# Trust only the distribution key for this kernel's Fedora release. Never
# import into the system keyring or run a previously unpacked compiler.
key=/etc/pki/rpm-gpg/RPM-GPG-KEY-fedora-$fedora-primary
db=$work/keys
mkdir "$db"
rpmkeys --dbpath "$db" --import "$key"
fingerprint=$(LC_ALL=C rpmkeys --dbpath "$db" --list | awk '{print $1}')
[[ $fingerprint =~ ^[[:xdigit:]]{40,64}$ ]] || { echo "expected one Fedora key" >&2; exit 1; }
keyid=${fingerprint: -8}
name=rust-$nvr.x86_64
rpm=$work/$name.rpm
if [[ -f $cache/$name.rpm ]]; then
    cp "$cache/$name.rpm" "$rpm"
else
    command -v nm-online >/dev/null && nm-online -q -t 120 || true
    base=https://kojipkgs.fedoraproject.org/packages/rust/$ver/$rel
    fetch() { curl -q --proto '=https' -sSfL --retry 5 --retry-connrefused -o "$1" "$base/$2"; }
    if ! fetch "$rpm" "data/signed/${keyid,,}/x86_64/$name.rpm"; then
        # Koji can prune the assembled file while keeping Fedora's signature.
        # Reassemble it with Koji's own reader, then run the same checks below.
        python3 -I -c 'import koji' 2>/dev/null || {
            echo "signed copy unavailable. Install python3-koji for older builds." >&2
            exit 1
        }
        fetch "$work/header" "data/sigcache/${keyid,,}/x86_64/$name.rpm.sig"
        fetch "$work/original" "x86_64/$name.rpm"
        python3 -I - "$work/header" "$work/original" "$rpm" <<'PYTHON'
import sys
from pathlib import Path
from koji import splice_rpm_sighdr

splice_rpm_sighdr(Path(sys.argv[1]).read_bytes(), sys.argv[2], sys.argv[3])
PYTHON
    fi
fi
# A digest alone also validates unsigned RPMs. Require a trusted signature
# and verify the package identity before extracting anything.
rpmkeys --dbpath "$db" --define '_pkgverify_level all' --checksig "$rpm" >&2
identity=$(rpm --dbpath "$db" -qp --qf '%{NAME}-%{VERSION}-%{RELEASE}.%{ARCH}' "$rpm")
[[ $identity == "$name" ]] || { echo "expected $name, received $identity" >&2; exit 1; }

# cpio stops at the archive trailer. A pipe could make rpm2cpio fail with SIGPIPE.
tc=$work/toolchain
mkdir "$tc"
rpm2cpio "$rpm" > "$work/compiler.cpio"
(cd "$tc" && cpio -idm --quiet --no-absolute-filenames < "$work/compiler.cpio")
got=$(LD_LIBRARY_PATH=$tc/usr/lib64 "$tc/usr/bin/rustc" --version)
[[ $got == "$want" ]] || { echo "rustc mismatch: kernel wants '$want', toolchain has '$got'" >&2; exit 1; }
if [[ ! -f $cache/$name.rpm ]]; then mv -T "$rpm" "$cache/$name.rpm"; fi
out=${NCT_OUT:-$here/build}/$kver
mkdir -p "$out"
cp "$here/nct6687_rs.rs" "$out/driver.rs"
cp "$here/board.c" "$here/Kbuild" "$out/"
rm -f "$out/nct6687_rs.ko"
LD_LIBRARY_PATH=$tc/usr/lib64 make -s -C "$kdir" M="$out" RUSTC="$tc/usr/bin/rustc" modules >&2
[[ -s $out/nct6687_rs.ko ]] || { echo "build failed" >&2; exit 1; }
echo "$out/nct6687_rs.ko"
