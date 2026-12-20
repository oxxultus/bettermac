# Helper builds and upgrades

Each helper compiles its own XPC protocol and `Shared/HelperTrust.swift`. The app compiles both protocols. Keep the source lists explicit in `project.yml` and regenerate the checked-in project with XcodeGen.

The launchd labels end in `v5` and `v11` for continuity. Battery revision 8 and fan revision 13 are their independent embedded `CFBundleVersion` values. Increment the affected target’s `CURRENT_PROJECT_VERSION` when shipping a helper change, including changes to shared trust logic. An app-only change requires only an app build number. Retain backwards-compatible XPC interfaces for existing installations.

The app validates the signed revision and checks the installed manifest. An old unversioned or ad hoc helper needs a one-time replacement. Rebuilding an unchanged revision under the same team does not prompt for an update. A newer signed revision blocks downgrade. Use **관리 → 재설치** to replace an equal revision deliberately.

Starting with 0.5.0, the signed app in /Applications requests SMAppService registration on first launch for supported, requested hardware. Each LaunchDaemons plist uses a bundle-relative BundleProgram. Registration may require approval in System Settings. Pending approval and a deliberate removal suppress automatic reinstallation. Automatic legacy updates require a verified older revision and skip fan revisions below 13. Use Settings → 헬퍼 관리 for deferred updates, explicit migration or coordinated removal. A Finder deletion cannot run this recovery sequence.

[ManageHelpers](../Modules/Sources/BetterMacApplication/Helpers/ManageHelpers.swift) validates every selected binary before mutation. [MacHelperRegistry](../BetterMac/Adapters/Helpers/MacHelperRegistry.swift) handles signing and registration. Migration removes legacy jobs before requesting registration. Approval or registration can fail after the old jobs are gone. Reopen helper management to approve or install again. Batch maintenance is not atomic across services.

The legacy installer checks staged digests, signing identity, label and executable path before stopping launchd. A per-service directory holds the original files until the new process is running. A failed replacement restores the files and original registration. If rollback fails, the error includes the retained backup path. A power loss or SIGKILL can also leave that directory behind. Inspect the files and launchd registration before manual recovery.

The app verifies XPC responsiveness separately after installation. A late XPC failure exposes the reinstall action. Successful launchd registration alone does not establish charging or fan control. Removal first requests hardware recovery, then unregisters and removes the tool and plist. User settings and presets survive removal. Use the in-app removal action before deleting the app bundle.

Run `bash Tests/HelperMaintenanceTests.sh` to simulate failures in a temporary directory with a stand-in launchd. No system jobs are touched by these tests.

Fan revisions before 13 could accumulate IOHID clients on every sensor poll. App 0.2.3 skips snapshots when a fan update is pending. Before stopping a running fan helper, the installer checks its PID in `hidutil dump clients`. More than 16 clients blocks the operation. This is a conservative maintenance limit chosen for BetterMac. It does not represent a documented macOS threshold. Save open work and restart the Mac before retrying a blocked upgrade. See [fan lifecycle](fan-lifecycle.md).
