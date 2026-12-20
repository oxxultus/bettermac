import Vision
import Foundation

enum TextRecognition {
    static func extract(_ input: URL, in folder: URL) throws -> URL {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.minimumTextHeight = 0.006
        request.usesLanguageCorrection = true
        let supported = try request.supportedRecognitionLanguages()
        request.recognitionLanguages = ["ko-KR", "en-US"].filter(supported.contains)
        func recognize(_ image: CGImage) throws -> String {
            try Task.checkCancellation()
            try VNImageRequestHandler(cgImage: image).perform([request])
            return (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
        }

        let text: String
        if FileKind.identify(input) == .pdf {
            guard let doc = CGPDFDocument(input as CFURL), doc.isUnlocked, doc.allowsCopying,
                  doc.allowsPrinting, doc.numberOfPages > 0 else { throw ConversionError.pdf }
            text = try (1...doc.numberOfPages).map { index in
                try autoreleasepool {
                    try Task.checkCancellation()
                    guard let page = doc.page(at: index) else { throw ConversionError.pdf }
                    let crop = page.getBoxRect(.cropBox)
                    guard !crop.isEmpty, !crop.isInfinite else { throw ConversionError.pdf }
                    let size = page.rotationAngle % 180 == 0 ? crop.size : CGSize(width: crop.height, height: crop.width)
                    let factor = 3200 / max(size.width, size.height)
                    let width = size.width * factor, height = size.height * factor
                    guard width.isFinite, height.isFinite,
                          let canvas = CGContext(data: nil, width: max(1, Int(width)), height: max(1, Int(height)),
                                                 bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(),
                                                 bitmapInfo: CGImageAlphaInfo.none.rawValue) else { throw ConversionError.pdf }
                    let rect = CGRect(x: 0, y: 0, width: canvas.width, height: canvas.height)
                    canvas.setFillColor(gray: 1, alpha: 1)
                    canvas.fill(rect)
                    // Core Graphics centers small PDF pages without enlarging them to a larger destination.
                    canvas.scaleBy(x: factor, y: factor)
                    canvas.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size),
                                                                rotate: 0, preserveAspectRatio: true))
                    canvas.drawPDFPage(page)
                    guard let image = canvas.makeImage() else { throw ConversionError.pdf }
                    return try recognize(image)
                }
            }.joined(separator: "\n\n")
        } else {
            text = try recognize(PhotoEncoder.decode(input, maxEdge: 4000))
        }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ConversionError.tool("읽을 수 있는 글자를 찾지 못했습니다.")
        }
        return try ConversionFiles.save(input, suffix: "txt", folder: folder, label: " OCR") {
            try Data(text.utf8).write(to: $0, options: .withoutOverwriting)
        }
    }
}
