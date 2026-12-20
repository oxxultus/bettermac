import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

@main
struct PhotoConversionTests {
    static func main() async throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: root) }
        let ctx = CGContext(data: nil, width: 64, height: 48, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(red: 0, green: 0.5, blue: 1, alpha: 0.8)
        ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 48))
        let input = root.appendingPathComponent("test.heic")
        let writer = CGImageDestinationCreateWithURL(input as CFURL, UTType.heic.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(writer, ctx.makeImage()!, [kCGImagePropertyOrientation: 6] as CFDictionary)
        precondition(CGImageDestinationFinalize(writer))
        let original = try Data(contentsOf: input)
        for (format, type) in [(PhotoFormat.jpeg, UTType.jpeg), (.png, .png), (.webP, .webP)] {
            let existing = root.appendingPathComponent("test.\(format.suffix)")
            let sentinel = Data("do not overwrite".utf8)
            try sentinel.write(to: existing)
            let result = try PhotoEncoder.convert(input, to: format, in: root)
            let unchanged = try Data(contentsOf: existing)
            precondition(unchanged == sentinel && existing != result)
            let source = CGImageSourceCreateWithURL(result as CFURL, nil)!
            let photo = CGImageSourceCreateImageAtIndex(source, 0, nil)!
            precondition(CGImageSourceGetType(source) as String? == type.identifier)
            precondition(photo.width == 48 && photo.height == 64)
            if format == .png {
                let converted = try PhotoEncoder.convert(result, to: .png, in: root)
                precondition(converted != result && fm.fileExists(atPath: result.path))
            }
        }
        let after = try Data(contentsOf: input)
        precondition(original == after)
        let invalid = root.appendingPathComponent("bad.heic")
        try Data("invalid".utf8).write(to: invalid)
        do {
            _ = try PhotoEncoder.convert(invalid, to: .jpeg, in: root)
            fatalError("Accepted corrupt photo")
        } catch PhotoEncoder.Failure.unsupported {}
        let before = try fm.contentsOfDirectory(atPath: root.path)
        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try PhotoEncoder.convert(input, to: .png, in: root)
        }
        do {
            _ = try await cancelled.value
            fatalError("Ignored cancellation")
        } catch is CancellationError {}
        let final = try fm.contentsOfDirectory(atPath: root.path)
        precondition(Set(before) == Set(final))
        print("Photo orientation, JPEG/PNG/WebP decoding, original and collision safety, invalid input and cancellation passed")
    }
}
