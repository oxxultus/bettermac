#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export LC_ALL=C
# Hash the build inputs, including local edits, independently of Git and Xcode.
inputs=(Modules/Package.swift Modules/Sources Core scripts/build-core.sh scripts/build-files.sh scripts/file-notices.py BetterMac BetterMacWidget BetterMacBatteryHelper BetterMacFanHelper Shared docs/privacy.html docs/terms.html docs/legal.css)
digest=$(
    {
        find "${inputs[@]}" -type f \( -name '*.rs' -o -name 'Cargo.toml' -o -name 'Cargo.lock' -o -name '*.sh' -o -name '*.py' -o -name '*.swift' -o -name '*.c' -o -name '*.svg' -o -name '*.m' -o -name '*.h' -o -name '*.txt' -o -name '*.entitlements' -o -name '*.plist' -o -name '*.png' -o -name '*.json' -o -name '*.html' -o -name '*.css' \)
        printf '%s\n' BetterMac.xcodeproj/project.pbxproj BetterMac.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved scripts/build-info.sh
    } | sort | while IFS= read -r file; do shasum -a 256 "$file"; done | shasum -a 256 | cut -d' ' -f1
)
echo "$digest"
if [[ "$(git rev-parse --show-toplevel 2>/dev/null || true)" == "$PWD" ]] && revision=$(git rev-parse --verify HEAD 2>/dev/null); then
    if [[ -n "$(git status --porcelain -- "${inputs[@]}" BetterMac.xcodeproj/project.pbxproj BetterMac.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved scripts/build-info.sh)" ]]; then
        revision="$revision + local changes"
    fi
    echo "$revision"
fi
