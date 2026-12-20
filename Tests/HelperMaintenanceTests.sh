#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export root
mkdir -p "$root/bin"
# Redirect every destination and launchd operation before exercising the real script.
sed -e "s|/Library/|$root/Library/|g" -e "s|export PATH=|export PATH=$root/bin:|" \
    -e 's/sleep 0.2/sleep 0.001/g' BetterMac/maintain-helper.sh > "$root/run"
! grep -q '"/Library/' "$root/run" || exit 1
cat > "$root/bin/launchctl" <<'STUB'
#!/bin/sh
set -eu
case "$1" in
    print)
        case "$2" in
            *.bundled) [ -f "$root/ready" ] || exit 113 ;;
            *) [ -f "$root/live" ] || exit 113 ;;
        esac
        echo "state = running"; echo "pid = 1234" ;;
    bootout) [ "${fail:-}" != bootout ] || exit 1; rm "$root/live" ;;
    bootstrap)
        if [ "${fail:-}" = bootstrap ] && ! grep -qx old "$3"; then exit 1; fi
        touch "$root/live" ;;
    *) exit 64 ;;
esac
STUB
chmod +x "$root/bin/launchctl"
label=com.bettermac.battery-helper-v5
tool="$root/Library/PrivilegedHelperTools/$label"
plist="$root/Library/LaunchDaemons/$label.plist"
mkdir -p "$(dirname "$tool")" "$(dirname "$plist")"
echo old > "$tool"; echo old > "$plist"; touch "$root/live"
unchanged() {
    grep -qx old "$tool"
    grep -qx old "$plist"
    test -f "$root/live"
    test ! -d "$(dirname "$tool")/.$label.transaction"
}
if /bin/sh "$root/run" handoff "$label" 2>"$root/message"; then exit 1; fi
grep -q '내장 헬퍼 실행' "$root/message"
unchanged
touch "$root/ready"
if fail=bootout /bin/sh "$root/run" handoff "$label" 2>/dev/null; then exit 1; fi
unchanged
echo "PASS: missing bundled process and failed bootout preserve the working job"
/bin/sh "$root/run" handoff "$label"
test ! -e "$tool" && test ! -e "$plist" && test ! -e "$root/live" || exit 1
/bin/sh "$root/run" remove "$label"
echo "PASS: handoff and repeated removal clean legacy files"

# A stale fan helper must remain running if disconnecting it risks the GUI session.
label=com.bettermac.fan-helper-v11
tool="$root/Library/PrivilegedHelperTools/$label"
plist="$root/Library/LaunchDaemons/$label.plist"
echo old > "$tool"; echo old > "$plist"; touch "$root/live"
cat > "$root/bin/hidutil" <<'STUB'
#!/bin/sh
set -eu
echo '<plist version="1.0"><dict><key>ClientRecords</key><array>'
for i in $(seq 1 "$connections"); do
    echo '<dict><key>PID</key><integer>1234</integer></dict>'
done
echo '</array></dict></plist>'
STUB
chmod +x "$root/bin/hidutil"
if connections=17 /bin/sh "$root/run" handoff "$label" 2>"$root/message"; then exit 1; fi
grep -q '17개' "$root/message"
unchanged
if connections=17 /bin/sh "$root/run" remove "$label" 2>"$root/message"; then exit 1; fi
grep -q '17개' "$root/message"
unchanged
connections=9 /bin/sh "$root/run" handoff "$label"
test ! -e "$tool" && test ! -e "$plist" && test ! -e "$root/live" || exit 1
echo "PASS: excessive fan HID clients block both handoff and removal before bootout"
