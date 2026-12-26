# Helper builds and upgrades

Each helper compiles its own XPC protocol and `Shared/HelperTrust.swift`. The app compiles both protocols. Keep the source lists explicit in `project.yml` and regenerate the checked-in project with XcodeGen.

## App-bundled services (0.5.1)

Battery revision 11 recovers expired charge holds. The XPC contract and fan revision 14 stay unchanged. A failed release keeps its ID for retry unless the ID was already removed. The app uses the bundled revision to update an older service when no active operation blocks handoff.

Battery revision 10 handles system sleep and wake without changing the XPC contract. Automatic discharge requires revision 10. Charge limits remain available with revisions 7–9 during handoff.

Battery revision 9 and fan revision 14 include the same [handoff guard](../Shared/BundledHelper.swift). Increment the affected helper build number when changing the executable, its XPC protocol or trust checks. Preserve the wire format across app updates.

| Installation | Executable and registration |
| --- | --- |
| Standalone | The old v5 and v11 files in /Library are read for migration and removal only. No code installs new standalone copies. |
| Already bundled in 0.5.0 | Existing SMAppService registrations under the original labels are recognized. |
| New or migrating | SMAppService uses an app-relative BundleProgram and separate .bundled labels, so approval can precede cleanup. |

1. [HelperPlan](../Modules/Sources/BetterMacDomain/Helpers/HelperPlan.swift) selects supported jobs. [ManageHelpers](../Modules/Sources/BetterMacApplication/Helpers/ManageHelpers.swift) checks signed versions and registers the replacement. A pending macOS approval leaves the legacy connection in place.
2. A staged daemon waits for its old executable, plist and cleanup transaction to disappear before creating the controller or opening the listener. No second hardware controller should run during approval. Active discharge, calibration or closed-lid protection defers the handoff.
3. [HelperManagement](../BetterMac/Presentation/State/Helpers/HelperManagement.swift) drains fan reads, restores automatic fan control and waits for settling. The old battery daemon releases its temporary assertions on shutdown. Its policy survives the handoff. Only an explicit uninstall requests a return to system charging defaults.
4. [MacHelperRegistry](../BetterMac/Adapters/Helpers/MacHelperRegistry.swift) combines cleanup into one administrator command. The [cleanup script](../BetterMac/maintain-helper.sh) requires a running replacement before retiring each service, checks HID usage, and keeps per-service backups through cleanup. A failure on the second service can leave the first one already migrated. Retry from Settings → 헬퍼 관리. A cancelled approval never authorizes further privileged actions.
5. The app resets XPC, checks the new endpoint and reapplies saved settings. Use `bash scripts/diagnose.sh` to inspect each job. An interrupted transaction may retain a protected backup directory. Inspect launchd state and both files before any manual recovery.

The app verifies XPC responsiveness separately after installation. A late XPC failure exposes the reinstall action. Successful launchd registration alone does not establish charging or fan control. Removal first requests hardware recovery, then unregisters and removes the tool and plist. User settings and presets survive removal. Use the in-app removal action before deleting the app bundle.

Run `bash Tests/HelperMaintenanceTests.sh` to simulate failures in a temporary directory with a stand-in launchd. No system jobs are touched by these tests.

Fan revisions before 13 could accumulate IOHID clients on every sensor poll. App 0.2.3 skips snapshots when a fan update is pending. Before stopping a running fan helper, the cleanup script checks its PID in `hidutil dump clients`. More than 16 clients blocks the operation. This is a conservative maintenance limit chosen for BetterMac. It does not represent a documented macOS threshold. Save open work and restart the Mac before retrying a blocked upgrade. See [fan lifecycle](fan-lifecycle.md).
