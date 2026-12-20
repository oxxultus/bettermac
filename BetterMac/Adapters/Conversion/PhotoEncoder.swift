import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import libwebp

enum PhotoFormat: String, CaseIterable {
    case jpeg = "JPEG", png = "PNG", webP = "WebP"

    var suffix: String { self == .jpeg ? "jpg" : rawValue.lowercased() }
}

enum PhotoEncoder {
    static let inputs: [UTType] = [.jpeg, .png, .heic, .heif, .webP, .tiff]

    enum Failure: LocalizedError {
        case unsupported, tooLarge, encoding
        var errorDescription: String? {
            switch self {
            case .unsupported: "지원하는 단일 사진을 선택하세요. 손상된 파일이나 애니메이션은 변환할 수 없습니다."
            case .tooLarge: "한 변이 16,383픽셀 이하이고 총 6천만 픽셀 이하인 사진을 선택하세요."
            case .encoding: "이미지를 저장 형식으로 변환하지 못했습니다."
            }
        }
    }

    static func convert(_ url: URL, to format: PhotoFormat, in folder: URL,
                        maxEdge: Int? = nil, percent: Int = 100, quality: Int = 90, limitKB: Int? = nil) throws -> URL {
        let image = try decode(url, maxEdge: maxEdge, percent: percent)
        try Task.checkCancellation()
        let bytes: Data
        if let limitKB {
            guard format != .png, (1...100_000).contains(limitKB) else { throw Failure.encoding }
            bytes = try compressed(image, source: url, as: format, limit: limitKB * 1000)
        } else {
            bytes = try encode(image, as: format, quality: min(100, max(1, quality)))
        }
        try Task.checkCancellation()
        return try ConversionFiles.save(url, suffix: format.suffix, folder: folder) {
            try bytes.write(to: $0, options: .withoutOverwriting)
        }
    }

    private static func compressed(_ original: CGImage, source: URL, as format: PhotoFormat, limit: Int) throws -> Data {
        var image = original
        while true {
            try Task.checkCancellation()
            let smallest = try autoreleasepool { try encode(image, as: format, quality: 25) }
            if smallest.count <= limit {
                var best = smallest
                var low = 26, high = 100
                while low <= high {
                    try Task.checkCancellation()
                    let q = (low + high) / 2
                    let data = try autoreleasepool { try encode(image, as: format, quality: q) }
                    if data.count <= limit { best = data; low = q + 1 } else { high = q - 1 }
                }
                return best
            }
            let edge = max(image.width, image.height)
            let smaller = Int(Double(edge) * sqrt(Double(limit) / Double(smallest.count)) * 0.9)
            guard smaller >= 1, smaller < edge else { throw ConversionError.tool("목표 용량을 늘려 주세요.") }
            image = try decode(source, maxEdge: smaller)
        }
    }

    static func inspect(_ url: URL) throws -> (source: CGImageSource, width: Int, height: Int) {
        try Task.checkCancellation()
        guard url.isFileURL,
              try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true,
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let type = CGImageSourceGetType(source) as String?, inputs.contains(where: { $0.identifier == type }),
              CGImageSourceGetCount(source) == 1,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { throw Failure.unsupported }
        guard min(width, height) > 0, max(width, height) <= 16_383, width * height <= 60_000_000 else {
            throw Failure.tooLarge
        }
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        return (5...8).contains(orientation) ? (source, height, width) : (source, width, height)
    }

    static func decode(_ url: URL, maxEdge: Int?, percent: Int = 100) throws -> CGImage {
        let (source, width, height) = try inspect(url)
        // Downsample during decode, applying EXIF rotation without copying location metadata.
        let longest = max(width, height) * min(100, max(1, percent)) / 100
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(1, min(longest, maxEdge ?? 16_383))
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw Failure.unsupported
        }
        return image
    }

    private static func encode(_ image: CGImage, as format: PhotoFormat, quality: Int) throws -> Data {
        let width = image.width, height = image.height
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else {
            throw Failure.encoding
        }
        if format == .jpeg {
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(rect)
        }
        context.draw(image, in: rect)
        if format == .webP {
            guard let rgba = context.data?.assumingMemoryBound(to: UInt8.self) else { throw Failure.encoding }
            // libwebp expects straight alpha. Skip the conversion for opaque pixels.
            for offset in stride(from: 0, to: height * width * 4, by: 4) {
                let alpha = Int(rgba[offset + 3])
                if alpha == 0 || alpha == 255 { continue }
                for channel in offset..<(offset + 3) {
                    rgba[channel] = UInt8(clamping: (Int(rgba[channel]) * 255 + alpha / 2) / alpha)
                }
            }
            var output: UnsafeMutablePointer<UInt8>?
            let size = WebPEncodeRGBA(rgba, Int32(width), Int32(height), Int32(context.bytesPerRow), Float(quality), &output)
            guard let output, size > 0 else { throw Failure.encoding }
            defer { WebPFree(output) }
            return Data(bytes: output, count: size)
        }
        let data = NSMutableData()
        let type = format == .jpeg ? UTType.jpeg : .png
        guard let result = context.makeImage(),
              let target = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            throw Failure.encoding
        }
        let options: [CFString: Any] = format == .jpeg ? [kCGImageDestinationLossyCompressionQuality: Double(quality) / 100] : [:]
        CGImageDestinationAddImage(target, result, options as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw Failure.encoding }
        return data as Data
    }
}
