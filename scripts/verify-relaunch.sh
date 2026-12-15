#!/bin/bash
# Observe Sparkle's relaunch without asking Launch Services to open a quitting app.
set -euo pipefail
previous=${1:?Pass the BetterMac PID captured before Install and Relaunch}
version=${2:?Pass the expected release version}
[[ "$previous" =~ ^[1-9][0-9]*$ && "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 2
app=/Applications/BetterMac.app
executable="$app/Contents/MacOS/BetterMac"
installed_pid() {
    /bin/ps -axo pid=,comm= | awk -v path="$executable" '$2 == path {print $1}'
}
deadline=$((SECONDS + 60))
while (( SECONDS < deadline )); do
    pid=$(installed_pid)
    if [[ "$pid" =~ ^[1-9][0-9]*$ && "$pid" != "$previous" ]]; then
        actual=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
        [[ "$actual" == "$version" ]] || { echo "Expected $version, found $actual" >&2; exit 1; }
        codesign --verify --deep --strict "$app"
        if [[ "$(installed_pid)" == "$pid" ]]; then
            echo "BetterMac $version is running (PID $pid)"
            exit 0
        fi
    fi
    sleep 1
done
echo "BetterMac did not relaunch as a single new process within 60 seconds." >&2
exit 1
