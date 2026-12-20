import Foundation
import IOKit.pwr_mgt

enum MacSleep {
    private static var systemSleepAssertion: IOPMAssertionID = 0
    private static var displaySleepAssertion: IOPMAssertionID = 0

    static func setPreventSleep(_ enabled: Bool) throws {
        if enabled {
            var createdSystemAssertion = false
            if systemSleepAssertion == 0 {
                let status = IOPMAssertionCreateWithName(
                    kIOPMAssertionTypePreventUserIdleSystemSleep as CFString,
                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                    "BetterMac 시스템 잠자기 방지" as CFString,
                    &systemSleepAssertion
                )
                guard status == kIOReturnSuccess else { throw ServiceError("시스템 잠자기 방지를 활성화하지 못했습니다.") }
                createdSystemAssertion = true
            }
            if displaySleepAssertion == 0 {
                let status = IOPMAssertionCreateWithName(
                    kIOPMAssertionTypeNoDisplaySleep as CFString,
                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                    "BetterMac 디스플레이 잠자기 방지" as CFString,
                    &displaySleepAssertion
                )
                guard status == kIOReturnSuccess else {
                    if createdSystemAssertion {
                        IOPMAssertionRelease(systemSleepAssertion)
                        systemSleepAssertion = 0
                    }
                    throw ServiceError("디스플레이 잠자기 방지를 활성화하지 못했습니다.")
                }
            }
        } else {
            if systemSleepAssertion != 0 {
                IOPMAssertionRelease(systemSleepAssertion)
                systemSleepAssertion = 0
            }
            if displaySleepAssertion != 0 {
                IOPMAssertionRelease(displaySleepAssertion)
                displaySleepAssertion = 0
            }
        }
    }
}
