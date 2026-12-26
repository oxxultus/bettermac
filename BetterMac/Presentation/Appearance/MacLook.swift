import SwiftUI

enum WindowTone: String, CaseIterable {
    case system = "시스템 설정", light = "라이트", black = "블랙"
    var scheme: ColorScheme? {
        switch self { case .system: nil; case .light: .light; case .black: .dark }
    }
}

extension ColorScheme {
    var notchSurface: Color { self == .dark ? Color(rgb: 0x07080B) : Color(rgb: 0xF7F8FA) }

    func notchTint(_ accent: Color) -> Color {
        guard self == .light, let ink = NSColor(accent).blended(withFraction: 0.38, of: .black) else { return accent }
        return Color(nsColor: ink)
    }
}

extension Color {
    init(rgb: Int) {
        self.init(.sRGB, red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255, blue: Double(rgb & 255) / 255)
    }

    var ink: Color {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return .primary }
        return c.redComponent * 0.299 + c.greenComponent * 0.587 + c.blueComponent * 0.114 > 0.55 ? .black : .white
    }
}

@MainActor
final class MacLook: ObservableObject {
    static let shared = MacLook()
    static let swatches = [0x88CCFF, 0x78EBD5, 0xB3ACFF, 0xF8C78A, 0xEDF1F9]
    static let names = ["하늘", "민트", "라벤더", "살구", "실버"]
    static let finishes = ["티타늄", "앰버", "제이드", "코랄", "라임", "오키드"]
    @Published var mode = WindowTone(rawValue: UserDefaults.standard.string(forKey: "WindowTone") ?? "") ?? .black {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "WindowTone"); applyAppearance() }
    }
    @Published var accent = UserDefaults.standard.object(forKey: "AccentRGB") as? Int ?? 0x88CCFF {
        didSet { UserDefaults.standard.set(accent, forKey: "AccentRGB") }
    }
    @Published var icon = UserDefaults.standard.string(forKey: "RobotIcon") ?? "D1" {
        didSet { UserDefaults.standard.set(icon, forKey: "RobotIcon"); applyIcon() }
    }
    @Published var quick = QuickAccess(defaults: .standard) {
        didSet { quick.save(to: .standard) }
    }
    @Published var notch = storedBool("NotchEnabled", default: true) {
        didSet { UserDefaults.standard.set(notch, forKey: "NotchEnabled") }
    }
    @Published var eyes = storedBool("NotchEyes", default: true) {
        didSet { UserDefaults.standard.set(eyes, forKey: "NotchEyes") }
    }
    @Published var screen = UserDefaults.standard.string(forKey: "NotchScreen") ?? "" {
        didSet { UserDefaults.standard.set(screen, forKey: "NotchScreen") }
    }

    var tint: Color { Color(rgb: accent) }
    func image(_ id: String) -> NSImage {
        NSImage(named: id == "D1" ? "AppIcon" : "Robot" + id) ?? Bundle.main.bundleURL.icon
    }

    func applyAppearance() {
        switch mode {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .black: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
    func applyIcon() { NSApp.applicationIconImage = image(icon) }
}

private extension URL {
    var icon: NSImage { NSWorkspace.shared.icon(forFile: path) }
}

extension NSScreen {
    var notchIdentifier: String {
        guard let number = deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber,
              let id = CGDisplayCreateUUIDFromDisplayID(number.uint32Value)?.takeRetainedValue() else { return localizedName }
        return CFUUIDCreateString(nil, id) as String
    }
}
