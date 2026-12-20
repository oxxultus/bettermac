#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:$PATH"
command -v rustc >/dev/null || { echo 'error: Apple Silicon용 Rust(rustc)가 필요합니다.' >&2; exit 1; }
export MACOSX_DEPLOYMENT_TARGET=14.0
out=.build/rust
mkdir -p "$out"
args=(--edition=2021 --target aarch64-apple-darwin --crate-name bettermac_core Core/lib.rs)
if [[ ${1:-} == test ]]; then
    rustc "${args[@]}" --test -o "$out/core-tests"
    "$out/core-tests"
fi
rustc "${args[@]}" --crate-type staticlib -C opt-level=2 -C panic=abort -o "$out/libbettermac_core.a"
