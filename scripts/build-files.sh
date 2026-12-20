#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export PATH="$HOME/.cargo/bin:/opt/homebrew/bin:$PATH"
export MACOSX_DEPLOYMENT_TARGET=14.0 CARGO_PROFILE_RELEASE_STRIP=none
target="$PWD/.build/rust/filetools"
cargo build -j4 --locked --manifest-path Core/Files/Cargo.toml --target-dir "$target" --release --target aarch64-apple-darwin
if [[ -n "${TARGET_BUILD_DIR:-}" ]]; then
    tool="$TARGET_BUILD_DIR/$CONTENTS_FOLDER_PATH/Helpers/BetterMacFiles"
    mkdir -p "$(dirname "$tool")"
    install -m 755 "$target/aarch64-apple-darwin/release/bettermac-files" "$tool"
    codesign --force --timestamp=none --sign "${EXPANDED_CODE_SIGN_IDENTITY:--}" "$tool"
fi
if [[ -n "${UNLOCALIZED_RESOURCES_FOLDER_PATH:-}" ]]; then
    python3 scripts/file-notices.py "$target" > "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/BetterMacFiles-LICENSE.txt"
fi
