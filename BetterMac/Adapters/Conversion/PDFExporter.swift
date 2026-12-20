import AppKit
import CoreGraphics

enum PaperSize: String, CaseIterable {
    case a4 = "A4", letter = "Letter"

    var size: CGSize {
        self == .a4 ? CGSize(width: 595.28, height: 841.89) : CGSize(width: 612, height: 792)
    }
}

enum PDFExporter {
    static func export(_ urls: [URL], in folder: URL, paper: PaperSize = .a4,
                       pages: String? = nil, engine: OfficeEngine = .automatic, progress: (Int) -> Void = { _ in }) throws -> URL {
        try Task.checkCancellation()
        let selection = try FileSelection(urls)
        guard folder.isFileURL, let first = urls.first, selection.extracting == (pages != nil) else {
            throw ConversionError.range
        }
        let fm = FileManager.default
        let scratch = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                 appropriateFor: folder, create: true)
        defer { try? fm.removeItem(at: scratch) }
        if urls.count == 1, let renderer = NativeDocument(first) {
            let pdf = try renderer.export(first, in: scratch, engine: engine)
            try Task.checkCancellation()
            return try ConversionFiles.save(first, suffix: "pdf", folder: folder) {
                try fm.moveItem(at: pdf, to: $0)
            }
        }
        let temporary = scratch.appendingPathComponent("output.pdf")
        var box = CGRect(origin: .zero, size: paper.size)
        guard let context = CGContext(temporary as CFURL, mediaBox: &box, nil) else { throw ConversionError.save }
        var count = 0
        do {
            for (index, url) in urls.enumerated() {
                try Task.checkCancellation()
                progress(index)
                count += try autoreleasepool {
                    guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                        throw ConversionError.unavailable
                    }
                    switch FileKind.identify(url) {
                    case .photo:
                        let image = try PhotoEncoder.decode(url, maxEdge: 3508)
                        let size = image.width > image.height ? CGSize(width: box.height, height: box.width) : box.size
                        begin(context, size: size)
                        let scale = min((size.width - 48) / CGFloat(image.width), (size.height - 48) / CGFloat(image.height))
                        let width = CGFloat(image.width) * scale, height = CGFloat(image.height) * scale
                        context.draw(image, in: CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2,
                                                       width: width, height: height))
                        context.endPDFPage()
                        return 1
                    case .document:
                        if let renderer = NativeDocument(url) {
                            let pdf = try renderer.export(url, in: scratch, engine: engine)
                            defer { try? fm.removeItem(at: pdf) }
                            return try append(pdf, pages: nil, into: context)
                        }
                        return try DocumentRenderer.draw(url, into: context, size: paper.size)
                    case .pdf:
                        return try append(url, pages: pages, into: context)
                    case .other, .archive: throw ConversionError.unsupported(url.lastPathComponent)
                    }
                }
            }
        } catch {
            context.closePDF()
            throw error
        }
        context.closePDF()
        try Task.checkCancellation()
        guard count > 0, CGPDFDocument(temporary as CFURL)?.numberOfPages == count else { throw ConversionError.save }
        let label = selection.extracting ? " 추출" : (urls.count > 1 ? " 외 \(urls.count - 1)개" : "")
        return try ConversionFiles.save(first, suffix: "pdf", folder: folder, label: label) {
            try fm.moveItem(at: temporary, to: $0)
        }
    }

    private static func begin(_ context: CGContext, size: CGSize) {
        var bounds = CGRect(origin: .zero, size: size)
        let data = Data(bytes: &bounds, count: MemoryLayout<CGRect>.size)
        context.beginPDFPage([kCGPDFContextMediaBox: data] as CFDictionary)
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(bounds)
    }

    private static func append(_ url: URL, pages: String?, into context: CGContext) throws -> Int {
        guard let document = CGPDFDocument(url as CFURL), document.isUnlocked, document.allowsCopying,
              document.allowsPrinting, document.numberOfPages > 0 else { throw ConversionError.pdf }
        let ranges = try pageRanges(pages, count: document.numberOfPages)
        var written = 0
        for range in ranges {
            for number in range {
                try Task.checkCancellation()
                guard let page = document.page(at: number) else { throw ConversionError.pdf }
                let crop = page.getBoxRect(.cropBox)
                guard !crop.isEmpty, !crop.isInfinite else { throw ConversionError.pdf }
                let size = page.rotationAngle % 180 == 0 ? crop.size : CGSize(width: crop.height, height: crop.width)
                begin(context, size: size)
                context.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size),
                                                              rotate: 0, preserveAspectRatio: true))
                context.drawPDFPage(page)
                context.endPDFPage()
                written += 1
            }
        }
        return written
    }

    static func pageRanges(_ pages: String?, count: Int) throws -> [ClosedRange<Int>] {
        guard count > 0 else { throw ConversionError.range }
        guard let pages else { return [1...count] }
        var used = IndexSet()
        return try pages.split(separator: ",", omittingEmptySubsequences: false).map { token in
            let ends = token.split(separator: "-", omittingEmptySubsequences: false)
                .map { Int($0.trimmingCharacters(in: .whitespaces)) }
            guard (1...2).contains(ends.count), let start = ends[0], let end = ends[ends.count - 1],
                  start > 0, start <= end, end <= count, !used.intersects(integersIn: start...end) else {
                throw ConversionError.range
            }
            used.insert(integersIn: start...end)
            return start...end
        }
    }
}
