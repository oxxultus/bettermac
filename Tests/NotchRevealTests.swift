import SwiftUI

private final class PanelSize: ObservableObject {
    @Published var height: CGFloat = 216
}

private struct TestPanel: View {
    @ObservedObject var size: PanelSize

    var body: some View {
        Color.white.frame(height: size.height).mask(alignment: .top) {
            NotchReveal(visibleHeight: size.height, radius: 26)
                .animation(.linear(duration: 3), value: size.height)
        }
    }
}

@main
struct NotchRevealTests {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
        let size = PanelSize()
        let host = NSHostingView(rootView: TestPanel(size: size))
        host.sizingOptions = []
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 198, width: 200, height: size.height),
                            styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.contentView = host

        // A constant-size host misses the one-frame recentering when the actual panel grows.
        func snapshot() -> NSBitmapImageRep {
            host.layoutSubtreeIfNeeded()
            let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: bitmap)
            return bitmap
        }
        try await Task.sleep(for: .milliseconds(80))
        let initial = snapshot()
        size.height = 414
        panel.setFrame(NSRect(x: 0, y: 0, width: 200, height: size.height), display: false)
        try await Task.sleep(for: .milliseconds(60))
        let frame = snapshot()
        precondition(frame.pixelsHigh > initial.pixelsHigh)
        let x = frame.pixelsWide / 2
        precondition(frame.colorAt(x: x, y: 0)!.alphaComponent > 0.99, "Notch header disappeared")
        precondition(frame.colorAt(x: x, y: frame.pixelsHigh - 1)!.alphaComponent < 0.01, "Reveal skipped")
        print("Notch header stays visible while the panel grows")
    }
}
