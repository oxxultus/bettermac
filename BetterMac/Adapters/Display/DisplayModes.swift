import CoreGraphics
import Foundation
import IOKit.graphics

struct DisplaySize: Hashable {
    let width: Int
    let height: Int
    var title: String { "\(width) × \(height)" }
    var doubled: Self { Self(width: width * 2, height: height * 2) }

    func fits(_ panel: Self) -> Bool { width <= panel.width && height <= panel.height }

    // Limit backing-store area for custom requests.
    func scaled(to requestedWidth: Int) -> Self? {
        guard width > 0, height > 0, (600...3072).contains(requestedWidth) else { return nil }
        let h = (Double(requestedWidth) * Double(height) / Double(width)).rounded()
        guard (600...3072).contains(h), requestedWidth * Int(h) <= 3072 * 1728 else { return nil }
        return Self(width: requestedWidth, height: Int(h))
    }
}

struct DisplayModeOption: Identifiable, Hashable {
    let id: Int32
    let logical: DisplaySize
    let pixels: DisplaySize
    let milliHz: Int
    var isHiDPI: Bool { pixels.width > logical.width && pixels.height > logical.height }
    var title: String { logical.title + (isHiDPI ? " · HiDPI" : "") }
    var rateTitle: String {
        if milliHz == 0 { return "가변 / 자동" }
        if milliHz % 1000 == 0 { return "\(milliHz / 1000) Hz" }
        return String(format: "%.2f Hz", Double(milliHz) / 1000)
    }
    func matchesHiDPI(_ size: DisplaySize) -> Bool {
        logical == size && pixels == size.doubled
    }
}

extension DisplayModeOption {
    init(_ mode: CGDisplayMode) {
        self.init(id: mode.ioDisplayModeID,
                  logical: DisplaySize(width: mode.width, height: mode.height),
                  pixels: DisplaySize(width: mode.pixelWidth, height: mode.pixelHeight),
                  milliHz: Int((mode.refreshRate * 1000).rounded()))
    }
}

struct DisplayModeCatalog {
    let current: DisplayModeOption
    let resolutions: [DisplayModeOption]
    let rates: [DisplayModeOption]

    init(current: DisplayModeOption, available: [DisplayModeOption]) {
        self.current = current
        let others = available.filter { $0.id != current.id }.sorted {
            let lhs = abs($0.milliHz - current.milliHz)
            let rhs = abs($1.milliHz - current.milliHz)
            return lhs == rhs ? $0.id < $1.id : lhs < rhs
        }
        let ordered = [current] + others
        var seen = Set<String>()
        resolutions = ordered.filter { seen.insert($0.title).inserted }.sorted {
            if $0.isHiDPI != $1.isHiDPI { return $0.isHiDPI }
            if $0.logical.width != $1.logical.width { return $0.logical.width > $1.logical.width }
            return $0.logical.height > $1.logical.height
        }
        var frequencies = Set<Int>()
        rates = ordered.filter {
            $0.logical == current.logical && $0.pixels == current.pixels && frequencies.insert($0.milliHz).inserted
        }.sorted { $0.milliHz > $1.milliHz }
    }

    func nativeHiDPI(for size: DisplaySize) -> DisplayModeOption? {
        resolutions.first { $0.logical == size && $0.isHiDPI }
    }
}

struct DisplayIdentity: Equatable {
    let id: CGDirectDisplayID
    let vendor: UInt32
    let model: UInt32
    let serial: UInt32

    init(_ id: CGDirectDisplayID) {
        self.id = id
        vendor = CGDisplayVendorNumber(id)
        model = CGDisplayModelNumber(id)
        serial = CGDisplaySerialNumber(id)
    }

    var connected: Bool { CGDisplayIsOnline(id) != 0 && self == Self(id) }
}

enum DisplayModes {
    static func panelSize(in modes: [CGDisplayMode]) -> DisplaySize? {
        // A 1920x1080 panel can have a 3840x2160 backing store. Only trust native timings.
        let native = modes.filter { $0.ioFlags & UInt32(kDisplayModeNativeFlag) != 0 }
        let sizes = Set(native.map { DisplaySize(width: $0.pixelWidth, height: $0.pixelHeight) })
        guard sizes.count == 1 else { return nil }
        return sizes.first
    }

    static func available(_ id: CGDirectDisplayID) -> [CGDisplayMode] {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        let modes = CGDisplayCopyAllDisplayModes(id, options) as? [CGDisplayMode] ?? []
        return modes.filter { $0.isUsableForDesktopGUI() && $0.width > 0 && $0.height > 0 }
    }

    static func current(_ id: CGDirectDisplayID) -> DisplayModeOption? {
        CGDisplayCopyDisplayMode(id).map(DisplayModeOption.init)
    }
}
