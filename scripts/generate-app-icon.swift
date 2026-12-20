import AppKit

// Run from the repository root. Keep the selected artwork intact and export
// the macOS safe area separately from the full-bleed site icon.
let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let destination = root.appendingPathComponent("BetterMac/Assets.xcassets/AppIcon.appiconset")
guard let source = NSImage(contentsOf: root.appendingPathComponent("Artwork/BetterMac.png")) else {
    fatalError("Missing BetterMac artwork")
}

func export(_ size: Int, inset: CGFloat, to file: URL) throws {
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
        let context = NSGraphicsContext(bitmapImageRep: bitmap) else { fatalError("Icon bitmap unavailable") }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    let side = CGFloat(size)
    let frame = NSRect(x: 0, y: 0, width: side, height: side).insetBy(dx: side * inset, dy: side * inset)
    let radius = frame.width * 0.224
    NSBezierPath(roundedRect: frame, xRadius: radius, yRadius: radius).addClip()
    source.draw(in: frame, from: .zero, operation: .copy, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()
    guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("Icon rendering failed") }
    try png.write(to: file, options: .atomic)
}

for size in [16, 32, 64, 128, 256, 512, 1024] {
    try export(size, inset: size < 64 ? 0.065 : 0.09765625,
               to: destination.appendingPathComponent("icon_\(size).png"))
}
try export(256, inset: 0, to: root.appendingPathComponent("docs/assets/icon.png"))
