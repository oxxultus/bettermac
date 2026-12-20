#!/bin/bash
# Enforce the import direction in addition to SwiftPM's target dependency graph.
set -euo pipefail
cd "$(dirname "$0")/.."
check_imports() {
    local directory=$1 allowed=$2
    find "$directory" -type f -name '*.swift' -exec awk -v allowed="$allowed" '
        /^[[:space:]]*(@[[:alnum:]_]+[[:space:]]+)*import[[:space:]]/ {
            line=$0
            sub(/^.*import[[:space:]]+/, "", line)
            sub(/^(class|struct|enum|protocol|typealias|func|var|let)[[:space:]]+/, "", line)
            sub(/[^[:alnum:]_].*$/, "", line)
            if (line !~ allowed) {
                print FILENAME ":" FNR ": unexpected dependency " line > "/dev/stderr"
                failed=1
            }
        }
        END { exit failed ? 1 : 0 }
    ' {} +
}
check_imports Modules/Sources/BetterMacDomain '^Foundation$'
check_imports Modules/Sources/BetterMacApplication '^(Foundation|BetterMacDomain)$'
# These calls belong in the app adapters even when the framework is re-exported.
if grep -Enr --include='*.swift' '(^|[^[:alnum:]_])(NSXPCConnection|BMCPowerUIChargeClient|SMAppService|BatteryHelperClient|FanHelperClient|IOServiceGetMatchingService)([^[:alnum:]_]|$)' BetterMac/Presentation Modules/Sources; then
    echo 'Use a port to reach the macOS adapter. See CONTRIBUTING.md.' >&2
    exit 1
fi
echo 'Module imports and control boundaries passed'
