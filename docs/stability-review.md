# Stability and publication review — 2026-09-18

## Changes

- Fan removal uses the OFF lifecycle: lock controls, drain operations, restore automatic control, then request administrator-authorized removal. Saved fan preferences are retained. Failed recovery does not remove the helper.
- Individual controls and presets share busy-state gating. Applied fan targets are separate from saved targets; failed batches invalidate the applied cache so temperature control cannot mistake rolled-back settings for active settings.
- Snapshot session IDs invalidate cached applied targets after helper restart, including reconnects that did not expose a transport error. Installation and observed snapshot failures also invalidate the cache.
- Fan RPC admission allows one control operation and one snapshot concurrently, without an unbounded queue. Batch payloads are limited to 4096 bytes before decoding. Busy requests fail explicitly. Admission is released before replies.
- Automatic recovery attempts every fan and global ownership release even after individual failures. Final verification determines success. Retry budgets do not interrupt blocked kernel calls.
- Fan and battery helper builds/update fingerprints remain independent. README now distinguishes implemented control paths from unverified hardware effects.
- Environment files, private-key/certificate formats, provisioning profiles and build reports are ignored by Git.

## Reproducible checks

Run `bash scripts/verify.sh` on macOS with Xcode. It runs policy/recovery tests without hardware writes, builds Debug and Release, and checks whitespace errors.

Final run passed: 10 battery policy/lease checks, eight fan wait/recovery/admission checks, and one grouped service-boundary test covering 4096/4097-byte payloads, cross-endpoint contention, malformed JSON, snapshot failure, reply reentrancy, and legacy snapshot decoding. Both native-arm64 Debug and Release builds passed. Xcode emitted destination-selection warnings, not compile errors.

These checks do not prove real-device behavior. This revision has not replaced installed root helpers or run physical fan/charging transitions. Earlier observations are recorded separately in the battery and fan investigation documents. Thermal/sailing physical enforcement, calibration, and multi-model compatibility remain unverified.

## Security and privacy scope

Pre-fix review covered 14 changed source-like files and their supporting deployment boundaries. Two resource-admission findings are addressed by the limits above. At the time of the September review, both helpers accepted XPC callers without checking code identity. The [0.2.2 upgrade](helper-build-isolation.md) adds a same-team, app-specific listener requirement. A production signing identity and negative-client integration tests are required before distribution. Bundle identifier or caller UID alone is not a complete fix. This is not a production security approval.
