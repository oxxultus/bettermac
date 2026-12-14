# Fan lifecycle verification

## 2026-12-14 — WindowServer watchdog during upgrade

At 10:26:35 KST the old fan service stopped. WindowServer logged 4,278 distinct IOHID connection removals for its PID through 10:27:09. The watchdog reported a 40-second gap in successful check-ins. Its sample showed the WindowServer dispatch thread limit reached and numerous IOKit frames. A new WindowServer and login session started without a kernel reboot. The timing and the leak strongly implicate bulk disconnection. The precise watchdog trigger was not independently reproduced.

The previous reader dynamically resolved Create/Copy APIs with no explicit transfer of their retained results. Revision 12 inherited this issue. Revision 13 uses one IOHID client per helper process, consumes each owned result once and borrows array members. The service serializes snapshots through its request gate. A read-only check on this Mac read 52 sensors across 256 snapshots and measured one IOHID client at each checkpoint. This does not establish multi-day behavior or validate manual fan transitions.

Avoid stress-testing the old service. Monitor its PID via `hidutil dump clients -f xml` without generating snapshots. The app stops polling obsolete versions and refuses to unload a fan service above the maintenance limit, including on removal.


## Latest result: batch control and measured readback

Installed helper SHA256: `6fc2ca4a3c25594440e401f05864cd8f8e9acdc8883cbbbe7da9c9487c52b6be` (verified equal to the bundle).

Fan commands now use one bounded batch, a serialized helper control queue, a shared 30-second handoff budget, target readback with up to three seconds for firmware propagation, and automatic rollback after partial failure. Snapshot reads use separate connections outside the control lock. The app prevents overlapping writes and only selects a preset after success; failed selection becomes unconfirmed. Monitor polling accelerates to one second during a batch and for eight seconds afterward. Six deterministic wait/encoding tests pass.

Live observations on this M4/macOS 27:
- Two 3300 RPM requests completed in 0.798 seconds. Readback targets: 3300/3300; measured: 3298/3319 RPM.
- UI balanced preset succeeded; targets: 3785/3785; measured: 3806/3767 RPM. Both values updated in the UI.
- OFF/ON preserved and reapplied the saved balanced targets without an error.
- IMPORTANT: releasing `Ftst` alone initially left both manual mode keys at 1. That earlier restoration assumption is superseded. The final helper clears per-fan modes with bounded arbitration, releases `Ftst`, and verifies restoration.
- Final restoration completed in 8.741 seconds; subsequent raw readings showed `Ftst=0`, both modes=3, both targets=0, and both measured RPM=0. Firmware may take over the mode keys after our zero writes; do not require a permanent zero after returning ownership.

Fast warmed target updates do not imply instantaneous physical fan acceleration or instantaneous system-ownership handoff. Other models/firmware and sustained thermal-curve behavior remain unverified.

## Follow-up: reproduced restoration failure

The installed helper matching SHA256 `ce3d7c8ec2a726e98fa48fa24a14e98a5f644a2c702e42c1e9054be824ff92a7` failed a direct XPC restoration request with `SMC 키 F0Md 쓰기 실패 (65666)`. UI loading worked, but restoration never completed. The earlier redundant-write avoidance was insufficient.

Correction: when `Ftst` is readable, release and verify that global ownership flag without requiring per-fan mode writes before or after release. Use direct mode restoration only when `Ftst` is unavailable. This matches the backend distinction in https://raw.githubusercontent.com/exelban/stats/master/SMC/smc.swift (`resetFanControl`). Both all-automatic presets and saved all-automatic activation use the global restoration path. Manual ownership acquisition now allows a three-second handoff before bounded retries. Timeout notifications are errors and preserve the underlying restoration message.

The corrected helper still requires installation and live OFF/ON verification. Do not mark the issue resolved based on compilation.

2026-09-18: Reactivation repeatedly wrote automatic mode even when the mode was already zero. The helper now reads mode first, avoids redundant writes, and verifies automatic ownership after releasing `Ftst`. Hardware verification is required after installing the new Fan Helper; compilation alone does not establish that firmware accepted the transition.

The app now serializes sensor refreshes, ignores sensor responses from a previous lifecycle, and waits for individual fan writes, presets, and sensor requests before restoring automatic control. Delayed launch restoration is invalidated by toggling the feature. Successful activation suppresses a second launch-time settings restoration.

The monitor displays measured RPM, not the requested RPM. Temperature curves use the highest reported sensor temperature instead of the first alphabetically sorted sensor.

Manual acceptance checks after helper update:
1. Save a fixed fan preset; disable Turbine. Confirm controls remain locked until automatic restoration completes.
2. Enable Turbine; confirm the saved preset applies without a first failed click and sensor readings resume.
3. Repeat while a preset request is pending. Confirm no old request overwrites automatic control after OFF.
4. With automatic mode saved, repeat OFF/ON. Confirm no redundant automatic-mode write error.
5. Change a battery setting twice. Confirm successful policy delivery is not classified as an error and adjacent identical notifications are suppressed.

Remaining limitation: physical fan speed ramps after a target is accepted. The UI must not equate target acceptance with instant measured RPM convergence.
