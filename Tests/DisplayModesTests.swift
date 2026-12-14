import Foundation

@main
struct DisplayModesTests {
    static func main() {
        let hd = DisplaySize(width: 1920, height: 1080)
        let qhd = DisplaySize(width: 2560, height: 1440)
        let standard = DisplayModeOption(id: 1, logical: hd, pixels: hd, milliHz: 60_000)
        let active = DisplayModeOption(id: 2, logical: hd, pixels: hd.doubled, milliHz: 59_940)
        let alternate = DisplayModeOption(id: 3, logical: hd, pixels: hd.doubled, milliHz: 60_000)
        let slower = DisplayModeOption(id: 4, logical: qhd, pixels: qhd.doubled, milliHz: 30_000)
        let preferred = DisplayModeOption(id: 5, logical: qhd, pixels: qhd.doubled, milliHz: 60_000)
        let modes = DisplayModeCatalog(current: active, available: [standard, alternate, slower, preferred, active])
        precondition(modes.resolutions == [preferred, active, standard])
        precondition(modes.rates == [alternate, active] && alternate.rateTitle != active.rateTitle)
        precondition(modes.nativeHiDPI(for: qhd) == preferred)
        let reconnected = DisplayModeCatalog(current: standard, available: [active])
        precondition(reconnected.nativeHiDPI(for: qhd) == nil && reconnected.rates == [standard])

        precondition(hd.scaled(to: 2560) == qhd && preferred.matchesVirtualSize(qhd))
        precondition(!standard.matchesVirtualSize(hd) && !active.matchesVirtualSize(qhd))
        precondition(hd.scaled(to: 3072)?.height == 1728)
        precondition(hd.scaled(to: Int.max) == nil && hd.scaled(to: -1) == nil)
        precondition(DisplaySize(width: 0, height: 0).scaled(to: 2560) == nil)
        precondition(DisplaySize(width: 4, height: 3).scaled(to: 3072) == nil)
        precondition(DisplaySize(width: 21, height: 9).scaled(to: 1280) == nil)
        print("Display mode selection, HiDPI bounds and readback passed")
    }
}
