# Battery control investigation — 2026-09-18

## Display classification — 2026-12-21

With protection and auto-discharge enabled, show automatic discharge when a physically attached adapter, valid telemetry, a level above the effective limit and current below −100 mA coincide. Charging takes priority. At the limit, continuing drain is battery use until AC actually supplies the load. The physical adapter check includes the live charger-count and voltage fallback used when input inhibition clears the external-power flags.

Observed on 0.5.5 with the lid closed: requested limit 65%, both discharge options enabled, 71%, −1,777 mA, battery output 21.075 W, input 0.115 W. The helper reported clamshell standby. This sample qualifies for the new display label. The label does not certify a CHIE write or a sleep assertion. Diagnostics, control policy, and the 15-second permit are unchanged. Live verification of the revised UI and the return to adapter use at 65% is pending.

## 0.4.1 — widget reporting and verification limits, 2026-12-15

The widget reads the existing power state. It does not change charging policy or issue adapter commands. In a closed-lid follow-up on 0.3.7 on December 14, two samples one minute apart showed 2.756 and 2.822 W from the battery and 0.080 and 0.079 W of input. The external display remained active at 75 Hz. The gauge still showed 100%. These samples confirm the power source during that interval only. A full descent, unplug recovery and the return to adapter power at 65% still need observation.

## 0.3.7 — physical adapter detection, 2026-12-14

On the M4 Pro, the first 0.3.6 discharge at 100% changed both ExternalConnected and AppleRawExternalConnected to false. The app withdrew its permit and the helper released display protection. ChargerCount remained 1 with an AppleRawAdapterDetails entry at 20 V / 55 W. The new app also accepts this combination as physical presence, separately from observed AC use. Neither negative current alone nor cached charger details with a zero count qualify. The helper and policy format are unchanged. Lifting CHIE did not immediately return the observed power source to AC. Check the actual source, current, and screen at the upper threshold.

Live check of 0.3.7 (build 14, `dffb8f8`) with helper 7, lid open, both discharge options enabled, upper 65% and resume 60%. The menu reported automatic discharge. The helper reported CHIE readback, held its own display assertion and recorded the previous SleepDisabled=false state. The external display stayed active at 75 Hz across permit renewals, including with Settings minimized. A separate user timer remained active. macOS reported battery power and negative current. An IOKit sample showed 13.503 W load, 13.416 W from battery and 0.087 W input while the gauge still showed 100%. Actual closed-lid operation, unplugging, a full descent and handoff to AC at 65% remain unverified.

## 0.3.6 — return from full and protected clamshell discharge, 2026-12-14

Revision 6 waited for the macOS 27 gauging signal to disappear. On the M4 Pro the signal remained present more than 15 minutes after FullyCharged=true, IsCharging=false, 100% and non-positive current were observed. The manual target remained 65%. A display of 100% by itself is insufficient. With automatic discharge selected, require at least ten seconds of consistent full and stopped readings before starting one descent while this signal persists. Do not restart at the lower sailing threshold. A fresh inactive gauging signal returns to normal policy.

Revision 7 stores the opt-in independently from a 15-second discharge permit renewed by the signed app. The helper checks the limit independently every five seconds. During automatic discharge, an opted-in active external screen requires a timed display assertion and the journaled sleep override before inhibiting adapter inflow. This covers closing the lid mid-discharge and temporarily affects manual sleep as well. An unknown lid fails closed. Loss of the display while closed, a missed renewal, a control failure, or reaching the upper limit restores adapter access before releasing sleep protection. The user's timer and charge-only hold are independent. Firmware calibration, charging hold and external-display stability cannot be inferred from an XPC acknowledgment.

Tests cover the full-charge delay, a 100% reading while still charging, one descent, lost telemetry, unplug, expired permission, lid transitions, removal of sleep inhibition and the upper target. Physical lid closure, monitor continuity, cable removal and arrival at the upper threshold require separate observation.

## 0.3.5 — clamshell priority and status colors, 2026-12-14

The requested settings on this Mac are 65% upper, 60% resume, automatic discharge on and clamshell display protection on. While macOS still reported gauging at 100%, the app kept that opt-in and the helper received autoDischarge=false and clamshellDischarge=false. External power remained available. Both checked builds used the installed revision 6 battery helper. No fan service changes were needed.

With the lid open after gauging, the helper can cut adapter inflow above 65%. Clamshell display protection blocks that cut when the lid is closed or unreadable. macOS may discharge the battery while the adapter stays connected, but the app cannot guarantee that rate or a descent to 65% with the lid closed. At 65% neither path requests adapter cutoff. Charging hold remains independent. Tests cover both lid states and the 66% to 65% boundary. A physical lid transition during discharge, post-gauging descent and return to adapter operation at 65% remain unverified.

The overview and menu card share one source classification. A charging sample is green, adapter use orange, confirmed adapter cutoff with negative current purple, other battery use blue. A negative current by itself is insufficient to show a forced discharge.

## 0.3.4 — macOS gauging and adapter recovery, 2026-12-14

On an M4 Pro running macOS 27.2.1, the app and helper retained 65% upper, 60% lower, sailing enabled and both discharge flags off across earlier upgrades. After 21.2 days since the previous full charge, powerd requested a full charge for gauging. PowerUIAgent reported ChargingUpForGauging, MCL target 65%, effective target 100%, override disallowed. A live ChargeInhibit assertion coexisted with +1187 mA at 100%. Later the battery was full with zero current while the system still reported gauging. [Apple documents occasional full charges](https://support.apple.com/102338).

On this build, currentChargeLimit returned the desktop limit (100) while getMCLLimitWithError and the manual target both returned 65. Use the manual getter for readback and OFF verification. Sub-80 requests go directly to the helper without first setting 100. The macOS 27 probe requires UI state 18, effective target 100 and no permitted override. A higher SOC alone does not identify gauging. These private selectors and state numbers need validation on other releases.

Auto discharge is an independent opt-in. The app retains the requested setting, withholds the adapter-cut request while gauging or when its macOS 27 query fails, and checks again every 30 seconds while connected. Keep the app running for this handoff. The helper retains its last accepted policy if the app quits. It independently gates adapter cutoff above the upper target and restores inflow at target or when the lid closes unless closed-lid discharge is explicitly enabled. The positive clamshell adapter switch inverts the existing saved flag without migrating it. Never infer automatic discharge from negative current alone.

Grouped tests cover gauging, unknown results, disconnect, completion, overshoot, upper/lower limits and the lid gate. A stable stop at 100% does not verify a lower target. Physical return to target, adapter restoration on lid closure, wake, and OFF/ON transitions still require observation. No new helper build is required.

## 0.3.1 — Apple Silicon compatibility

Only an internal IOPS battery or the AppleSmartBattery service enables battery features. An external UPS alone cannot enable them. Hardware visibility is independent of saved feature choices and limits. A basic build can show battery information. The combined native and helper policy requires a successful helper control probe before edits, since the native setter alone cannot enforce the entire policy. PowerUI also needs the expected selectors and a successful status query.

The M4 Pro read-only probe detected the internal power source. Desktop, UPS and Air feature visibility were checked with fixtures. No charging transition, helper replacement, or additional physical Mac was tested for this release. Requested limits, accepted policy and observed charging remain separate. Sub-80% enforcement, thermal behavior and recovery require model-specific observation.

## 0.2.3 session recovery — 2026-12-14

The WindowServer watchdog interrupted fan maintenance before the battery helper was replaced. The original battery service continued running through the session restart. The Mac was still on AC at 65%, not charging, with ChargeInhibit attributed to that same service. No adapter cutoff was requested. The [fan incident](fan-lifecycle.md) prompted a guard against unloading a helper with excessive IOHID connections.

## 0.2.2 helper maintenance — 2026-12-14

The active policy before migration was 65% upper, 60% lower, 36°C, sailing enabled, automatic discharge off. These are observed settings on this Mac. Preserve each installation’s own policy. An adapter-connected 65% reading with ChargeInhibit establishes a hold at that instant. The UI labels forced discharge only with a matching helper diagnostic.

Revision 6 validates both stored and incoming limits, commits policy after applying it, and attempts to restore the previous state on failure. Shutdown stops policy reapplication before releasing the hold. Removal keeps the app settings, and a cancelled removal requests the saved policy again. Failed control recovery leaves the helper installed.

Isolated tests cover bad bounds, non-finite temperature, launchd failures and reinstall. Live OFF/ON, physical removal, authorization cancellation, discharge, calibration and temperature threshold crossings still need separate hardware observation. Never infer these results from a successful install or XPC reply.

## 0.2.1 display verification — 2026-12-14

The overview and detail views share the battery plot. The dashed line is the configured limit. Missing samples no longer create artificial drops to zero. No policy or helper source changed. The policy and observation checks passed without hardware writes. Live OFF/ON, thermal behavior and charge enforcement were not re-tested.

## OFF/ON observation follow-up — 16:15 KST

At target 70%, after OFF/ON, actual SOC was 71%, IsCharging Yes, current +5748mA with the adapter connected and a ChargeInhibit assertion present. A later read showed IsCharging No and -945mA while ExternalConnected and ExternalChargeCapable remained Yes. This demonstrates delayed behavior, not proof of a specific backend cause or ChargeInhibit efficacy.

The app now separates accepted settings from observed charge cessation. Above/at the requested upper limit it requires non-charging and non-positive current samples spanning five seconds. Missing telemetry, disconnection and below-limit operation are explicitly unverified. Activation blocks for at most 30 seconds after the command acknowledgment, then exposes persistent inline observation status. After 120 seconds without confirmation it warns, retains the saved policy, offers reapply and continues observing. Later confirmation clears the inline warning; renewed charging restarts observation. No adapter-cut fallback or firmware/backend writes were added. Thermal and sailing efficacy are not established by this upper-limit observation.

Verification: four grouped observation tests plus the existing battery/fan/service regressions passed. Debug and Release builds passed; final reapply-button/copy changes were rebuilt in Debug. Relaunched the app and verified the live 71% / target 70% / approximately -922mA view includes “상한 70% 이상에서 충전 중지 관측됨”. Battery Helper hash still matches the installed version; no helper replacement was needed. The new OFF/ON loading and timeout paths were covered at the observation-state level, not by another physical OFF/ON cycle.

## Required behavior

Custom 75% upper limit must survive OFF/ON. At the upper limit, restore adapter power and inhibit charging; do not repeatedly force discharge to the lower threshold. The lower threshold controls when charging resumes after battery depletion. Default clamshell behavior must preserve adapter power. Optional clamshell discharge must restore its scoped sleep override without modifying the user's Zolpidem preference.

## Evidence and limitations

Machine: Mac16,7, M4 Pro; macOS 27.0 (26A428); firmware 20457.1.29.

- Installed AlDente: 1.39.3. Its official 1.39 release notes describe rebuilt macOS 27 charge control and an opt-in for limits below 80%: https://github.com/AppHouseKitchen/AlDente-Battery_Care_and_Monitoring/releases
- Read-only inspection of the installed executable identifies separate `PreferencesBackend`, `PowerUIBackend`, `GoldenGateSMCBackend`, and `TahoeSMCBackend` implementations. Preferences diagnostics mention defaults readback, PowerUI activation, notification, and a discharge-key pulse. This identifies an investigation path, not a complete verified algorithm.
- AlDente's localized help explicitly warns that charging-state changes can take minutes. An immediate stale reading alone does not prove failure.
- BetterMac's PowerUI `setMCLLimit(75)` returned error 4; available native limits were 80, 85, 90, 95, 100. This does NOT establish that 75% is impossible through another backend.
- Direct `bfF0` access returned `kIOReturnNotPrivileged`, including as root. Legacy CHTE/CH0B/CH0C writes failed with SMC result 132. Public corroboration: https://github.com/charlie0129/batt/issues/152
- CHIE adapter-control writes/readback succeeded. Adapter inhibition is not charge inhibition and can break closed-lid display operation.
- The root preferences domain contains top-level `isManuallyChargeLimited = 1`, `MCLFeatureState = 1`, `mclLimitValue = 75`. The preferences path must not be confused with the native API getter. Readback alone remains insufficient proof of enforcement.

## Fix and verification

The macOS 27 policy previously bypassed removed legacy charging keys only for limits >=80. A 75% policy still called those failing keys. Normal-temperature, non-calibration policies now route custom limits through the root preferences backend, verify the saved values, and post `com.apple.smartcharging.defaultschanged`. Duplicate notifications are avoided after a successful notification; external preference changes are checked on subsequent policy ticks. Removed the unsubstantiated limit-suffixed notification. Independent CHIE forced-discharge and clamshell safety handling remain separate.

Before deploying this change, the machine reached 75%, with `ExternalConnected = Yes`, `ExternalChargeCapable = Yes`, `IsCharging = No`, `Amperage = 0`. This supports that the preferences route can hold 75% on this machine; it is not a claim of universal firmware compatibility.

Build succeeded. Eight clamshell/sleep-lease tests passed. Installed helper SHA-256 matched the build: `46e7a687d37eb208bcc94cab8ed96e347f9ba4113298a38bf87503586645e3b0`. Actual XPC restore returned `success=true 충전 복구됨`; reapply returned `success=true 정책 적용됨`; saved policy retained upper 75, lower 70, temperature 35. Immediately afterwards `pmset` reported 75%, AC attached, not charging.

## Acceptance criteria

1. Save 75%; apply the correct backend and read back its actual setting.
2. Confirm charge inhibition separately from adapter supply and battery current over enough time for asynchronous propagation.
3. OFF restores normal control; ON reapplies 75% without re-entering it. Transition controls remain locked until completion or a bounded explicit failure.
4. Holding the upper limit does not force continuous discharge/recharge cycles.
5. Clamshell default does not cut adapter power; optional discharge restores the original sleep state on completion, OFF, and helper shutdown/recovery.

Reopened the rebuilt app and inspected its accessibility state: Battery Helper connected/latest, battery 75%, adapter use, limit 75%, no notifications. The UI still describes sub-80 control as SMC; this copy needs correction because the active macOS 27 path is preferences-based. PowerUI's native getter still reports 100; do not use that getter to reject a successfully observed custom preference limit.

Remaining verification: full UI OFF/ON lifecycle and extended observation, lower-threshold hysteresis, high-temperature and calibration control on this firmware, and closed-lid external-display behavior. These were not established by the normal-temperature 75% test. In particular, calibration and temperature-stop branches still use legacy charging control and need separate backend work; do not describe all battery modes as verified.

## Closed-lid observation — 14:14–14:16 KST

User reported being in clamshell mode. Read-only IOKit inspection confirmed `AppleClamshellState = Yes`, `SleepDisabled = No`, battery 75%, `ExternalConnected = Yes`, `ExternalChargeCapable = Yes`, `IsCharging = No`, and `Amperage = 0`. This verifies closed-lid adapter-powered charge holding, not the optional forced-discharge sleep override. The optional override was not enabled and the charge limit was not changed for this observation.

The clamshell option now follows the adjacent option's leading icon/text, trailing named switch, full-width row, and secondary help styling. Replaced the inaccurate SMC-only sub-80 description with backend-neutral compatibility wording.

`system_profiler` additionally confirmed Odyssey G5 online as the main display (3840×2160, UI 1920×1080 at 180 Hz). UI rebuild succeeded; reopened app screenshot confirmed both option switches align at the trailing edge, with the clamshell switch OFF. Battery remained 75% in the reopened UI. Forced-discharge operation while closed remains untested; do not confuse this observation with that test.

## Correction after changing limit to 70% — 14:20 KST

With lid closed, clamshell discharge OFF, upper 70/lower 65, actual current was approximately -1999mA at 75% while the adapter remained connected and SleepDisabled remained false. Thus the previous statement that clamshell OFF guarantees adapter-only power was too strong. The gate prevents app-requested CHIE inhibition; it does not establish control over firmware-originated discharge. The actual cause of this observed discharge remains unverified.

UI previously inferred forced discharge from above-limit SOC plus negative current. It now reports battery use and adapter attachment separately unless a responsive, current helper reports successful CHIE write/readback. The helper emits the confirmation only after the macOS 27 CHIE operation succeeds. Legacy/unconfirmed paths remain conservatively labeled battery use. This is an attribution fix, not proof that firmware-driven discharge has been prevented.

## Separate adapter control and protection audit — 14:29 KST

- Added a separate adapter power-cut card, using the existing persisted `autoDischarge` flag as the explicit opt-in. Both client policy paths now forward it; helper normal policy requires enabled policy, opt-in, and SOC above upper before requesting adapter inhibition. Clamshell permission is subordinate to this switch. Ordinary charge-limit operation no longer requests adapter inhibition even with the lid open.
- User-facing overview calls confirmed discharge “자동 방전”; it still explicitly identifies confirmed adapter inhibition. Unattributed negative current is battery use, not a fabricated confirmation of automatic control.
- Found current macOS 27 settings backend ignores the requested lower threshold and previously attempted unavailable legacy charging keys on over-temperature. Independent temperature and restart-threshold controls are therefore disabled in this backend's UI, while stored user preferences are retained. This describes BetterMac's implemented backend, not a universal macOS limitation.
- Removed misleading lower-threshold success/status claims in this backend. The app passes temperature 0 to mean no custom thermal enforcement; helper accepts that sentinel. The macOS 27 normal policy no longer falls into legacy SMC control when hot. macOS hardware protection is not disabled by this change.
- Legacy direct-control logic now preserves charging state between lower and upper thresholds, stops at upper, resumes at/below lower, and stops at temperature threshold without the previous below-20% exemption. Thermal OFF no longer silently means 45°C protection. These legacy decisions are tested in simulation, NOT validated on another Mac.
- Ten tests passed: eight existing lease/lid cases plus grouped adapter opt-in/target and legacy thermal/hysteresis boundary cases. Do not claim physical thermal cutoff or configured lower-threshold enforcement on this machine. Those remain unavailable in this implementation.
- Build succeeded; installed helper hash matched `3bd5d47161495ac31f50cfa2674ee529ccff72593c2da9f79582007914b3b4a2`. Reopened app and visually verified separate adapter card OFF, subordinate clamshell control disabled, thermal/restart controls OFF and disabled with explanatory text. Persisted policy: upper 70, lower 65 (not enforced by this backend), temperature 0, autoDischarge false, clamshellDischarge false. Closed-lid battery continued 73→72% with adapter attached; no deliberate adapter-cut or overheat test was performed.

## Implementation revision — 14:39 KST

The earlier UI-disabled state is superseded by these implementations, not by a claim of complete hardware validation:

- Automatic-discharge display now covers above-target, negative-current operation with adapter attached and a responsive/current helper, as well as confirmed CHIE control. Details distinguish observed target reduction from confirmed adapter inhibition.
- Modern temperature control explicitly requires the separate adapter-cut opt-in. It cuts at the threshold, resumes below/equal threshold minus 2°C, respects clamshell permission, and refuses to drain at/below 20%. A blocked clamshell request is labeled waiting, not protected. Actual heat-triggered cutoff is untested.
- A bounded `ChargeInhibit` IOPM assertion probe succeeded both in the normal user context and through the root diagnostic: creation result 0 and release result 0. This only verifies API acceptance, not physical charging inhibition.
- Added `ChargeHoldLease`: charging-only assertion, 60-second release timeout, renewed each helper policy tick; released on OFF, calibration, shutdown and policy errors. It never requests DisableInflow or sleep suppression. Sailing uses an explicit optional policy field and XPC argument; missing old field means OFF. On entering sailing/restarting, conservatively hold in the middle band; release at/below lower; continue charging through the band until upper, then hold. Upper-limit preferences remain unchanged.
- UI exposes sailing as experimental with physical validation pending. Do not replace it with repeated adapter-cut cycles. API success must not be presented as observed inhibition.
- Ten grouped policy/lease tests passed, including thermal entry/recovery/low-battery/disabled cases and sailing upper/lower/middle-band/OFF cases. Build succeeded. Need actual positive-current → inhibited-current → resumed-current measurement before declaring sailing effective on this firmware.
- Installed helper hash matched `309d60d088148783108c36f38e66668760b98c8eb69b9178e23d05c3b32c2591`. The actual `ChargeHoldLease` implementation also successfully created, renewed and released its timed assertion in a bounded diagnostic. Reopened app showed 71%, target 70%, automatic discharge with adapter attached, explicit adapter cut OFF, thermal control waiting for adapter-cut opt-in, and sailing ON with experimental warning. The current battery was already not charging; this observation does not prove the assertion can stop positive charging current.

## Independent thermal protection — 14:45 KST

Supersedes the adapter-cut thermal design above. Modern thermal protection now requests the same charging-only assertion as sailing, using the logical OR of their hold reasons. Cooling by 2°C releases only the thermal reason; sailing can continue holding. Temperature protection no longer depends on adapter-cut opt-in, lid permission, sleep inhibition, or a 20% discharge floor. It can run with charge management OFF (upper limit 100, sailing disabled). Explicit adapter cutting remains a separate request. Ten tests pass, including hot-at-lower/cool-at-upper continued hold and cool-at-lower release. Actual hot-battery charging inhibition remains untested.

At 14:45, target 70% was reached: IOKit reported SOC 70, Amperage 0, IsCharging No, adapter connected/charge-capable. The live app accessibility state also showed “어댑터 사용”. Thus the adapter-use display branch works; the earlier screenshot at 70% was a transient battery-use reading before current settled. This does not independently prove ChargeInhibit efficacy, since the system limit was also 70%.

## 0.4.4 · Closed-lid timer (2026-12-18)

- Battery helper 8 adds a per-connection timer request. Revision 7 remains compatible with existing battery policies. The timer never requests an adapter cut, changes a charge target, or starts discharge.
- The saved option defaults to off. While the timer runs, the app renews a hold every 5 seconds for up to 15 seconds or the remaining time. The helper reads back `SleepDisabled` before acknowledging. Disconnect cancels that client's hold. A policy pass expires stalled clients. The last timer or discharge owner restores the journaled setting.
- On the test Mac, the saved policy matched the pre-upgrade copy. At the 65% target, macOS reported AC attached, not charging and a charge inhibition assertion from the new helper. The fan service stayed running.
- With lid open, enabling the option alone kept `SleepDisabled=0`. Starting the timer set it to 1. Toggling off returned it to 0 with both normal timer assertions still present. Toggling on restored 1. Stopping dropped both assertions, restored 0 and removed the journal.
- A one-minute custom timer expired with the option still selected. macOS reported `SleepDisabled=0`, no app sleep assertions and no remaining journal. Both controls were then returned to off. Physical lid closure, sustained operation on battery, and simultaneous live adapter cut remain unverified. Overlapping holds were tested with injected power state.

## 0.5.0 · Control boundaries and maintenance (2026-12-20)

- The app computes a [ChargePolicy](../Modules/Sources/BetterMacDomain/Battery/ChargePolicy.swift) and sends it through [ApplyChargePolicy](../Modules/Sources/BetterMacApplication/Battery/ApplyChargePolicy.swift). Sub-80 custom limits skip the native write. Rejected native writes and failed helper acknowledgements remain separate outcomes. An accepted request still requires telemetry from BatteryLimitObservation.
- No change to battery daemon revision 8, its saved policy format, fan daemon revision 13 or their XPC contracts. A normal update keeps current legacy jobs. Explicit migration or removal requests recovery first and checks native 100% readback where supported. Active discharge or calibration blocks these operations. A fresh registration may require approval.
- Before updating this Mac, app and helper settings both requested 65%. macOS showed AC attached, 65%, not charging. The saved setting takes precedence over historical examples. The read-only diagnostic reports settings and observed state separately.
- Fake-port tests cover routing and failure, preflight and migration. They do not verify physical charge inhibition, a full discharge cycle, a fresh macOS approval or live removal. Check the signed app on a separate test installation before treating those paths as hardware-tested.
- Installed the notarized 0.5.0 (20) release via the 0.4.4 Sparkle button on Apple Silicon. All 84 bundle files and symlinks matched the release, as did the build input digest. Both legacy daemons kept their PIDs, executable and plist contents. Charge and fan preferences and the helper policy matched the backup. The running app reported a 65% target, adapter power and observed charge stop near the target. macOS independently reported 65%, AC attached, not charging. Both fans returned live RPM. This check did not change any thresholds or fan targets.

## 0.5.1 · Automatic bundled handoff (2026-12-20)

- Battery helper 9 waits for the legacy files and cleanup transaction to disappear before starting its controller. The old controller releases transient assertions when it exits. Handoff deliberately preserves the policy file, including sub-80 targets. Explicit removal still restores system control. No SMC register or threshold behavior changed.
- The signed 0.5.0 baseline reported 65% on the adapter with charging inhibited. Fake registry and isolated launchd tests covered missing approval, failed startup, failed bootout, repeated cleanup and excessive fan HID clients. Production authorization, XPC reconnection and actual power observations require separate checks.

- Installed 0.5.1 through Sparkle. All 86 bundle entries matched. The automatic path ran but stopped before registering. macOS reported no background-task management record for either .bundled service despite both plists being present. Existing jobs, 65% upper limit and adapter hold remained in place.
- 0.5.2 distinguishes the first missing record from a missing manifest or executable. Signature and version checks still precede registration. Registration must return enabled or awaiting approval before any further action.

## 0.5.2–0.5.3 · Bundled handoff observed (2026-12-20)

- On the test Mac, launching the signed 0.5.2 build registered both bundled services. After approval, the two standalone jobs and their four files were gone. launchd reported the BetterMac parent bundle and relative LaunchServices executables, and the app recorded battery revision 9 and fan revision 14.
- The app preference and saved policy both remained at 65%. macOS reported AC attached, 65%, not charging. The charge inhibit assertion belonged to the new battery process. Both fans returned live speeds near the saved 3,300 RPM target. No charge threshold or fan preset was changed for this check.
- 0.5.3 changes presentation only for these controls. Normal connections and successful background restores stay quiet. Approval, unavailable control and failures remain visible. Advanced recovery is under Settings → App management → Advanced. This observation does not test a fresh account, forced discharge, closed-lid operation, uninstallation or other Mac models.
- The public Sparkle feed upgraded 0.5.2 (22) to 0.5.3 (24) and relaunched a new app process. All 86 installed bundle entries matched the published build. The 35 checked battery, fan and menu preferences and the parsed battery policy matched the pre-update backup.
- Both in-bundle jobs kept their process IDs. Their code hashes matched before and after the update, so this verifies continuity with unchanged helper binaries. A future change to the helper executable still needs a separate revision-change test. macOS continued to report AC attached, 65%, not charging, with the same charge inhibit owner. The signed app reported the hold near 65% and measured 3,292 and 3,306 RPM. No routine connection alert appeared.

## Feature management (2026-12-21, source only)

- Settings and the Volt page use the same activation and restore path. On successful OFF the app persists the disabled feature, stops battery sampling and routine control probes, and retains the saved charge limit. A failed restore keeps Volt visible and enabled. Helper registration and Zolpidem's separate lid lease remain available.
- A local harness using simulated connections checked failed and successful restore replies, skipped reads after OFF and resubmission of the saved 65% limit when re-enabled. It did not exercise PowerUI, SMC or the installed helpers. No backend or helper binary changed. Live OFF/ON, charge inhibition at the saved limit, and concurrent closed-lid operation still need hardware verification.

## 0.6.0 · In-app update continuity (2026-12-21)

- A signed Sparkle update from 0.5.5 to 0.6.0 preserved the app and helper policy, including a saved 65% limit. Both bundled helper processes remained running. The app reported a hold and macOS reported AC connected, 65% and not charging. Fan telemetry resumed on both channels.
- This observation does not establish that inhibition caused the hold. No new control request, forced discharge, OFF/ON cycle or lid transition was induced. The notch uses the existing control views and does not implement a second charging path.

## 0.6.2 · Notch controls (2026-12-21)

- On the 0.6.1 upgrade, both live helper processes continued running, the saved limit matched the active helper policy, and macOS reported 65% on AC, not charging. Fan readings and the saved preset were still visible.
- The new quick limits use the existing bounded charge-limit setting and require an explicit selection. Opening the disclosure or editing the tile list does not submit a policy. No backend or helper update is required. Live changes to the charging limit and closed-lid discharge remain untested in this revision.

## 0.7.2 · Manual sleep during discharge (2026-12-22)

- With the lid closed and an external display active, the 0.7.1 helper held a display assertion and a journal with original=false. macOS reported SleepDisabled=1 even with the lid timer off. The saved upper and lower limits were 65% and 60%. At 79%, the adapter was attached but input was about 0.09 W and battery current was −408 mA.
- Revision 10 removes both sleep overrides from automatic discharge. Only the explicit closed-lid timer can acquire the journal. An old journal still restores the original value on startup. The app withholds automatic discharge permits from older helpers while retaining charge controls on revisions 7–9.
- The helper acknowledges idle queries immediately. On [system will sleep](https://developer.apple.com/library/archive/qa/qa1340/_index.html) it invalidates the permit, restores adapter input when a cut is pending and acknowledges even if the write fails. It leaves charge settings intact. A wake requires fresh permission for automatic discharge. A lid-induced or unidentified sleep during a closed-lid cut pauses further cuts until the lid opens, avoiding repeat sleeps. A reported software sleep has no such latch.
- Full verification passed, including 16 helper policy tests. A local simulation registered the IOKit listener and exercised 79% → manual sleep → wake → 65%, a clamshell sleep and an injected adapter restoration failure with simulated SMC I/O. No sleep command was issued. Physical sleep, wake from a keyboard, input power during sleep, sustained clamshell discharge and enforcement at 65% still need live observation. Firmware may override the requested limit.
- Live update on M4 Pro running macOS 27.3 from 0.7.1 to the notarized 0.7.2 (33) retained the battery policy. Of 42 checked preferences only the battery helper revision changed. Sparkle and the UI verification tool opened the app concurrently. Closing one instance normally left a single process with both helpers responding.
- With the lid closed and the external display online at 180 Hz, SleepDisabled changed from 1 to 0, the recovery journal disappeared and only the battery helper's charge hold remained. At 78% battery, input was 0.081 W and battery output was 3.729 W. No sleep transition appeared in the power log during the update. This verifies simultaneous active discharge and removal of the global sleep block, not an end-to-end sleep cycle.

## 0.7.3 · In-app update and expired charge hold (2026-12-26)

- Sparkle updated 0.7.2 (33) to 0.7.3 (34) on this Mac. All 91 installed bundle entries matched the notarized build. The battery and fan helpers continued running with unchanged process IDs. The helper policy was unchanged. Of 43 preferences compared, only the start timestamp for indefinite idle prevention changed when the app renewed its assertions.
- Requested and persisted upper limit was 65% in both app and helper. With the lid open, macOS reported AC attached, 65%, no charging and 0 mA. System sleep was enabled. The app held its requested idle and display assertions. No closed-lid lease journal was present. These readings do not verify a new charge or discharge cycle.
- Volt reported a repeated release failure, IOReturn `-536870206` (kIOReturnBadArgument). The macOS power log records a ChargeInhibit timeout on December 22 for the same revision 10 helper process. That predates the UI update. No active ChargeInhibit assertion was visible at inspection.
- Replayed the production TimedPowerAssertion with stubbed IOKit calls. After a successful acquisition and renewal, an expired ID returning kIOReturnBadArgument on refresh and release caused three attempts to release the same ID with no replacement. Verify recovery after expiry and preserve genuine release errors before relying on the hysteresis hold. No helper restart, sleep command, charge-limit change or forced discharge was performed.

## 0.7.4 · Charge hold recovery (2026-12-26)

- Battery helper 11 clears a retired assertion on successful release, a missing ID, or an invalid ID whose properties no longer exist. A live ID with a release error stays available for retry. The same policy pass creates one replacement only when a hold is requested. Adapter input, sleep policy and stored limits are unchanged.
- All 18 battery tests passed. Cases cover renewal, expiry while held or switching off, an invalid argument for an existing ID, permission failures and retry after replacement rejection.
- A separate IOKit check on this Mac created an inactive assertion and retired it outside the controller. The next renewal encountered release error `-536870206`, verified the missing ID and replaced it once. Cleanup released the replacement successfully. This check did not assert a charge hold or inhibit sleep.
- The update from 0.7.3 (34) to 0.7.4 (35) preserved the helper policy and 65% upper and 60% lower limits. All 91 installed entries matched the signed release. Fan helper 14 continued in the same process. The indefinite idle timer renewed its start timestamp.
- macOS rejected the first automatic registration with SMAppServiceErrorDomain 1 just after removing the old battery job. General Settings → App Management → Advanced → Connect Bundled Helper successfully registered revision 11 on retry. The old release error disappeared from Volt. Initial automatic registration remains a separate failure case.
- On AC with the lid open, IOPMCopyAssertionsByProcess reported one active ChargeInhibit request with the same ID across 72 seconds of sampling, beyond its 60-second timeout. macOS showed 65%, no charging, 0 mA and system sleep enabled. A complete discharge, lower-threshold recharge and sleep/wake cycle were not performed.
