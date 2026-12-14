import AppKit

// Static app identity mirrors the four-cell status icon; live state belongs only in the menu bar.
let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
for size in [16, 32, 64, 128, 256, 512, 1024] {
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
        let context = NSGraphicsContext(bitmapImageRep: bitmap) else { fatalError("Icon context failed") }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let scale = CGFloat(size) / 1024
    let transform = AffineTransform(scale: scale)
    (transform as NSAffineTransform).concat()
    NSColor(calibratedWhite: 0.96, alpha: 1).setFill()
    NSBezierPath(roundedRect: NSRect(x: 40, y: 40, width: 944, height: 944), xRadius: 208, yRadius: 208).fill()
    NSColor(calibratedRed: 0.08, green: 0.43, blue: 0.96, alpha: 1).setFill()
    for row in 0..<2 {
        for column in 0..<2 {
            NSBezierPath(roundedRect: NSRect(x: 208 + column * 328, y: 208 + row * 328, width: 280, height: 280), xRadius: 58, yRadius: 58).fill()
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    guard let png = bitmap.representation(using: .png, properties: [:]) else { fatalError("Icon rendering failed") }
    try png.write(to: destination.appendingPathComponent("icon_\(size).png"), options: .atomic)
}
