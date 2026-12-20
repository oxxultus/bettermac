import AppKit
import PDFKit
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

@main
struct PhotoConversionTests {
    @MainActor static func main() async throws {
        _ = NSApplication.shared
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
        let half = try PhotoEncoder.convert(input, to: .webP, in: root, percent: 50, quality: 55)
        let limited = try PhotoEncoder.convert(input, to: .jpeg, in: root, maxEdge: 32, quality: 75)
        for output in [half, limited] {
            let resized = try PhotoEncoder.decode(output, maxEdge: 1920)
            precondition(resized.width == 24 && resized.height == 32)
        }

        let doc = root.appendingPathComponent("sample.rtf")
        let title = NSAttributedString(string: "한글 문서 Hello")
        let data = try title.data(from: NSRange(location: 0, length: title.length),
                                  documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        try data.write(to: doc)
        let text = root.appendingPathComponent("notes.txt")
        try String(repeating: "first page\n", count: 90).appending("last page").write(to: text, atomically: true, encoding: .utf8)
        let state = FileConversion()
        state.load([input])
        precondition(state.target == .image(.jpeg))
        state.resize = .percent
        state.percent = "0"
        precondition(state.validation != nil)
        state.load([doc, input, text])
        precondition(state.target == .pdf && state.combining && state.validation == nil)
        state.move(1, by: -1)
        precondition(state.files == [input, doc, text])
        let ordered = state.files
        state.remove(1)
        precondition(state.files == [input, text])
        state.cancel()
        precondition(state.stage == .empty && state.files.isEmpty && state.results.isEmpty)
        state.load([doc, input, text])
        state.start()
        state.cancel()
        while state.stage == .running { await Task.yield() }
        precondition(state.results.isEmpty && state.message?.contains("취소") == true)
        state.reset()
        let pdf = try await Task.detached { try PDFExporter.export(ordered, in: root) }.value
        let combined = PDFDocument(url: pdf)!
        precondition(combined.pageCount >= 4)
        precondition(combined.page(at: 1)?.string?.contains("한글 문서") == true)
        precondition(combined.page(at: combined.pageCount - 1)?.string?.contains("last page") == true)
        state.load([pdf])
        precondition(state.selection.extracting && state.validation != nil)
        let excerpt = try PDFExporter.export([pdf], in: root, pages: "3, 1-2")
        let extracted = PDFDocument(url: excerpt)!
        precondition(extracted.pageCount == 3 && extracted.page(at: 0)?.string?.contains("first page") == true)
        precondition(extracted.page(at: 2)?.string?.contains("Hello") == true)
        let duplicate = try PDFExporter.export([pdf], in: root, pages: "1")
        precondition(duplicate != excerpt && PDFDocument(url: excerpt)?.pageCount == 3)
        let beforeFailure = try fm.contentsOfDirectory(atPath: root.path)
        for range in ["", "0", "1-0", "1,1", "1-2,2", "999"] {
            do {
                _ = try PDFExporter.export([pdf], in: root, pages: range)
                fatalError("Accepted an invalid page range")
            } catch ConversionError.range {}
        }
        do {
            _ = try PDFExporter.export([input, invalid], in: root)
            fatalError("Saved a partial PDF")
        } catch PhotoEncoder.Failure.unsupported {}
        let afterFailure = try fm.contentsOfDirectory(atPath: root.path)
        let unchangedDocument = try Data(contentsOf: doc)
        precondition(Set(beforeFailure) == Set(afterFailure) && unchangedDocument == data)
        state.load([input, half])
        precondition(state.target == .pdf && state.combining)
        let imagesPDF = try PDFExporter.export(state.files, in: root)
        precondition(PDFDocument(url: imagesPDF)?.pageCount == 2)
        let capped = try PhotoEncoder.convert(input, to: .jpeg, in: root, limitKB: 2)
        let cappedBytes = try Data(contentsOf: capped)
        precondition(cappedBytes.count <= 2000)
        let renamed = try FileTools.copy(text, in: root, prefix: "자료", number: 7)
        let saved = try Data(contentsOf: renamed)
        precondition(renamed.lastPathComponent == "자료_007.txt" && saved == (try? Data(contentsOf: text)))
        for prefix in ["자료", "../escape"] {
            do {
                _ = try FileTools.copy(text, in: root, prefix: prefix, number: 7)
                fatalError("Allowed overwrite or invalid name")
            } catch ConversionError.tool {}
        }
        let archive = try FileTools.archive([input, renamed], unpack: false, in: root)
        let unpacked = try FileTools.archive([archive], unpack: true, in: root)
        let roundTrip = try Data(contentsOf: unpacked.appendingPathComponent(renamed.lastPathComponent))
        precondition(roundTrip == saved)
        let malicious = root.appendingPathComponent("escape.zip")
        try Data(base64Encoded: "UEsDBBQAAAAAAKsVlV37OSuCAwAAAAMAAAAKAAAALi4vb3V0c2lkZWJhZFBLAQIUAxQAAAAAAKsVlV37OSuCAwAAAAMAAAAKAAAAAAAAAAAAAACAAQAAAAAuLi9vdXRzaWRlUEsFBgAAAAABAAEAOAAAACsAAAAAAA==")!.write(to: malicious)
        do {
            _ = try FileTools.archive([malicious], unpack: true, in: root)
            fatalError("Unsafe ZIP extracted")
        } catch ConversionError.tool {}
        precondition(!fm.fileExists(atPath: root.appendingPathComponent("escape").path))
        let ocrSource = try PDFExporter.export([doc], in: root)
        let recognized = try await Task.detached { try TextRecognition.extract(ocrSource, in: root) }.value
        let words = try String(contentsOf: recognized, encoding: .utf8)
        precondition(words.lowercased().contains("hello"))
        let book = URL(fileURLWithPath: "상품.XLSX")
        precondition(NativeDocument(book) == .excel)
        precondition(NativeDocument.excel.useEmbedded(book, engine: .automatic, installed: false))
        precondition(!NativeDocument.excel.useEmbedded(book, engine: .automatic, installed: true))
        precondition(NativeDocument.excel.useEmbedded(book, engine: .embedded, installed: true))
        let legacy = URL(fileURLWithPath: "기존.xls")
        precondition(!NativeDocument.excel.useEmbedded(legacy, engine: .automatic, installed: false))
        let word = root.appendingPathComponent("한글과 표.docx")
        try title.data(from: NSRange(location: 0, length: title.length),
                       documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]).write(to: word)
        let exported = try await Task.detached { try PDFExporter.export([word], in: root, engine: .embedded) }.value
        precondition(PDFDocument(url: exported)?.string?.contains("Hello") == true)
        precondition(NativeDocument(URL(fileURLWithPath: "자료.ppt")) == .powerpoint)
        precondition(NativeDocument(URL(fileURLWithPath: "문서.hwpx")) == .hangul)
        print("Photo merge, target size, numbered copies, ZIP round trip, unsafe ZIP rejection and offline OCR passed")
        print("Resizing, format routing, Korean RTF, pagination, merge, extraction and collision safety passed")
    }
}
