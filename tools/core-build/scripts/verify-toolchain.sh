#!/usr/bin/env bash
set -euo pipefail
repo=$1
export PATH="$(cygpath -u "$USERPROFILE")/.cargo/bin:$PATH"
lock="$repo/tools/core-build/locks/msys2-packages.lock"
tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT
config="$repo/tools/core-build/locks/pacman-toolchain.conf"
pacman --config "$config" -Q | sort > "$tmp"
if ! diff -u <(grep -vE '^(#|$)' "$lock" | sort) "$tmp"; then
    echo 'MSYS2 包版本与锁定清单不一致' >&2
    exit 1
fi
if [[ "$MSYSTEM" != UCRT64 ]]; then
    echo "MSYSTEM 必须为 UCRT64，当前为 $MSYSTEM" >&2
    exit 1
fi
[[ "$(gcc -dumpfullversion)" == 16.1.0 ]]
[[ "$(g++ -dumpfullversion)" == 16.1.0 ]]
[[ "$(ld --version | head -n1)" == 'GNU ld (GNU Binutils) 2.47.20260726' ]]
[[ "$(meson --version)" == 1.11.2 ]]
[[ "$(ninja --version)" == 1.13.2 ]]
[[ "$(pkg-config --version)" == 3.0.4 ]]
[[ "$(cmake --version | head -n1)" == 'cmake version 4.4.2' ]]
[[ "$(python --version 2>&1)" == 'Python 3.14.6' ]]
[[ "$(nasm -v)" == 'NASM version 3.02 compiled on Jul  4 2026' ]]
rustup run 1.100.1-x86_64-pc-windows-gnu rustc --version | grep -q '^rustc 1.100.1 '
rustup run 1.100.1-x86_64-pc-windows-gnu cargo --version | grep -q '^cargo 1.100.1 '
[[ "$(rustup run 1.100.1-x86_64-pc-windows-gnu rustc -vV | grep '^commit-hash:' | cut -d' ' -f2)" == 20ddd01716a87c0fcf06ae4752d85a4abc15bcdf ]]
echo '工具链锁定校验通过'
