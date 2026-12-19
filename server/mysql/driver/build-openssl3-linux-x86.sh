#!/usr/bin/env bash
# Rootless build for an x86_64 Debian 13 build host. No package installation.
set -euo pipefail
umask 077
test "$(uname -s)" = Linux && test "$(uname -m)" = x86_64 || {
    echo 'This build is scoped to an x86_64 Linux (Debian 13) host.' >&2
    exit 2
}
if (( $# != 1 )); then
    echo "Usage: $0 NEW_BUILD_DIRECTORY" >&2
    exit 2
fi
here=$(cd -- "$(dirname -- "$0")" && pwd -P)
mkdir -- "$1"  # Must be new; never overwrite a user's checkout.
d=$(cd -- "$1" && pwd -P)
mkdir -- "$d"/{debs,root,target}
pin=49466d3e54eb6879893042a860f3d15c63e71f36

# All dependency bytes are locked to their Debian archive package SHA-256.
# Failed/moved packages are errors, not an invitation to pick a newer version.
python3 - "$here/openssl3-linux-x86-packages.tsv" "$d/debs" <<'PY'
import concurrent.futures
import hashlib
from pathlib import Path
import subprocess
import sys

manifest, out = map(Path, sys.argv[1:])
entries = [row.split("\t") for row in manifest.read_text().splitlines() if row.strip()]

def download(entry):
    arch, name, version, sha256, url = entry
    if arch not in ("amd64", "i386") or not url.startswith("https://deb.debian.org/debian/pool/"):
        raise ValueError(f"Unexpected archive entry: {arch} {name}")
    dest = out / f"{arch}-{name}.deb"
    subprocess.run(["curl", "-fsSL", "--retry", "2", "--max-time", "90", url, "-o", str(dest)], check=True)
    if hashlib.sha256(dest.read_bytes()).hexdigest() != sha256:
        raise ValueError(f"Checksum mismatch: {arch} {name} {version}")
    return f"{arch} {name} {version}"

with concurrent.futures.ThreadPoolExecutor(max_workers=8) as executor:
    for verified in executor.map(download, entries):
        print("Verified:", verified, flush=True)
PY
for file in "$d"/debs/amd64-*.deb; do dpkg-deb -x "$file" "$d/root"; done
for file in "$d"/debs/i386-*.deb; do dpkg-deb -x "$file" "$d/target"; done

git -C "$d" init -q source
git -C "$d/source" fetch --depth 1 https://github.com/Mac-Andreas/omp-MySQL.git "$pin"
git -C "$d/source" checkout -q --detach FETCH_HEAD
test "$(git -C "$d/source" rev-parse HEAD)" = "$pin"
git -C "$d/source" submodule update --init --recursive --depth 1 --jobs 8
git -C "$d/source" submodule status --recursive | tee "$d/submodules.txt"
if grep -q '^[^ ]' "$d/submodules.txt"; then
    echo 'Submodule checkout does not match the pinned gitlinks' >&2
    exit 1
fi

export PATH="$d/root/usr/bin:$PATH"
# The extracted CMake dependencies are host architecture, not the i386 target libs.
export LD_LIBRARY_PATH="$d/root/usr/lib/x86_64-linux-gnu"
lib="$d/target/usr/lib/i386-linux-gnu"
"$d/root/usr/bin/cmake" -S "$d/source" -B "$d/build" \
    -DCMAKE_BUILD_TYPE=Release -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=x86 -DCMAKE_SYSROOT="$d/root" \
    -DCMAKE_C_COMPILER="$d/root/usr/bin/i686-linux-gnu-gcc-14" -DCMAKE_CXX_COMPILER="$d/root/usr/bin/i686-linux-gnu-g++-14" \
    -DCMAKE_C_FLAGS="-isystem $d/target/usr/include/i386-linux-gnu" \
    -DCMAKE_CXX_FLAGS="-msse2 -isystem $d/target/usr/include/i386-linux-gnu" \
    "-DCMAKE_SHARED_LINKER_FLAGS=-Wl,-rpath-link,$lib" "-DCMAKE_EXE_LINKER_FLAGS=-Wl,-rpath-link,$lib" \
    -DOPENSSL_INCLUDE_DIR="$d/target/usr/include" -DOPENSSL_SSL_LIBRARY="$lib/libssl.so" \
    -DOPENSSL_CRYPTO_LIBRARY="$lib/libcrypto.so" -DCMAKE_BUILD_RPATH_USE_ORIGIN=ON -DCMAKE_SKIP_RPATH=ON
"$d/root/usr/bin/cmake" --build "$d/build" --target omp-mysql --parallel 5

binary="$d/build/omp-mysql.so"
readelf -h "$binary" > "$d/elf-header.txt"
readelf -d "$binary" > "$d/elf-deps.txt"
grep -Eq 'Class:[[:space:]]+ELF32' "$d/elf-header.txt"
grep -Eq 'Machine:[[:space:]]+Intel 80386' "$d/elf-header.txt"
grep -Fq '[libssl.so.3]' "$d/elf-deps.txt"
grep -Fq '[libcrypto.so.3]' "$d/elf-deps.txt"
if grep -Eq '\[(libssl|libcrypto)\.so\.1\.1\]|RPATH|RUNPATH' "$d/elf-deps.txt"; then
    echo 'Unexpected legacy TLS or embedded library search path' >&2
    exit 1
fi
readelf --version-info "$binary" > "$d/elf-versions.txt"
sha256sum "$binary"
printf 'Matching Pawn header: %s\n' "$d/source/include/omp-mysql.inc"
