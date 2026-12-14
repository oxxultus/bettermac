#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
export root
mkdir -p "$root/bin"
# Redirect every destination and launchd operation before exercising the real script.
sed -e "s|/Library/|$root/Library/|g" -e "s|export PATH=|export PATH=$root/bin:|" \
    -e 's/install -o root -g wheel/install/' BetterMac/maintain-helper.sh > "$root/run"
! grep -q '"/Library/' "$root/run" || exit 1
cat > "$root/bin/launchctl" <<'STUB'
#!/bin/sh
set -eu
case "$1" in
    print) [ -f "$root/live" ] || exit 113; echo "state = running"; echo "pid = 1234" ;;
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
sed "s|/Library/|$root/Library/|g" "BetterMacBatteryHelper/$label.plist" > "$root/source"
echo old > "$tool"; echo old > "$plist"; touch "$root/live"
checksum() { shasum -a 256 "$1" | cut -d' ' -f1; }
installFixture() {
    /bin/sh "$root/run" install "$label" /bin/echo "$root/source" "${digest:-$(checksum /bin/echo)}" "$(checksum "$root/source")" "${rule:-anchor apple}"
}
unchanged() {
    grep -qx old "$tool"
    grep -qx old "$plist"
    test -f "$root/live"
    test ! -d "$(dirname "$tool")/.$label.transaction"
}
if digest=bad installFixture 2>/dev/null; then exit 1; fi
if rule='identifier "invalid"' installFixture 2>/dev/null; then exit 1; fi
unchanged
echo "PASS: staged digest and signature rejection"
if fail=bootout /bin/sh "$root/run" remove "$label" 2>/dev/null; then exit 1; fi
unchanged
echo "PASS: failed bootout preserves both files and running service"
if fail=bootstrap installFixture 2>/dev/null; then exit 1; fi
unchanged
echo "PASS: failed bootstrap restores previous files and registration"
installFixture
cmp "$tool" /bin/echo
cmp "$plist" "$root/source"
test -f "$root/live"
/bin/sh "$root/run" remove "$label"
test ! -e "$tool" && test ! -e "$plist" && test ! -e "$root/live" || exit 1
/bin/sh "$root/run" remove "$label"
installFixture
cmp "$tool" /bin/echo
test -f "$root/live"
echo "PASS: update, removal, repeated removal and clean reinstall"

# A stale fan helper must remain running if disconnecting it risks the GUI session.
label=com.bettermac.fan-helper-v11
tool="$root/Library/PrivilegedHelperTools/$label"
plist="$root/Library/LaunchDaemons/$label.plist"
echo old > "$tool"; echo old > "$plist"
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
sed "s|/Library/|$root/Library/|g" "BetterMacFanHelper/$label.plist" > "$root/source"
if connections=17 installFixture 2>"$root/message"; then exit 1; fi
grep -q '17개' "$root/message"
unchanged
if connections=17 /bin/sh "$root/run" remove "$label" 2>"$root/message"; then exit 1; fi
grep -q '17개' "$root/message"
unchanged
connections=9 /bin/sh "$root/run" remove "$label"
test ! -e "$tool" && test ! -e "$plist" && test ! -e "$root/live" || exit 1
echo "PASS: excessive fan HID clients block both update and removal before bootout"
