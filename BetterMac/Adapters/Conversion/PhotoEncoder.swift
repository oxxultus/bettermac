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
        case unsupported, tooLarge, encoding, naming
        var errorDescription: String? {
            switch self {
            case .unsupported: "지원하는 단일 사진을 선택하세요. 손상된 파일이나 애니메이션은 변환할 수 없습니다."
            case .tooLarge: "한 변이 16,383픽셀 이하이고 총 6천만 픽셀 이하인 사진을 선택하세요."
            case .encoding: "이미지를 저장 형식으로 변환하지 못했습니다."
            case .naming: "같은 이름의 파일이 너무 많습니다. 다른 폴더를 선택하세요."
            }
        }
    }

    static func convert(_ url: URL, to format: PhotoFormat, in folder: URL) throws -> URL {
        try Task.checkCancellation()
        guard url.isFileURL, folder.isFileURL,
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
        // Decode at the original size, baking in orientation without copying the source's EXIF or GPS.
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height)
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw Failure.unsupported
        }
        try Task.checkCancellation()
        let bytes = try encode(image, as: format)
        let base = url.deletingPathExtension().lastPathComponent
        for index in 1...9999 {
            try Task.checkCancellation()
            let name = index == 1 ? base : "\(base) \(index)"
            let output = folder.appendingPathComponent(name).appendingPathExtension(format.suffix)
            do {
                // Reserve the file exclusively, even if another writer picked the same name.
                try bytes.write(to: output, options: .withoutOverwriting)
                return output
            } catch CocoaError.fileWriteFileExists { continue }
        }
        throw Failure.naming
    }

    private static func encode(_ image: CGImage, as format: PhotoFormat) throws -> Data {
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
            let size = WebPEncodeRGBA(rgba, Int32(width), Int32(height), Int32(context.bytesPerRow), 90, &output)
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
        CGImageDestinationAddImage(target, result, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { throw Failure.encoding }
        return data as Data
    }
}
