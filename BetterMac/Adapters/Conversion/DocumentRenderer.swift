import AppKit

enum DocumentRenderer {
    private static func read(_ url: URL) throws -> NSAttributedString {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard (1...32_000_000).contains(size) else { throw ConversionError.document }
        let type: NSAttributedString.DocumentType
        switch url.pathExtension.lowercased() {
        case "docx": type = .officeOpenXML
        case "doc": type = .docFormat
        case "odt": type = .openDocument
        case "rtf": type = .rtf
        default:
            var encoding = String.Encoding.utf8
            let text = try String(contentsOf: url, usedEncoding: &encoding)
            guard !text.contains("\0") else { throw ConversionError.document }
            return NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 12)])
        }
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        return try NSAttributedString(data: data, options: [.documentType: type], documentAttributes: nil)
    }

    static func draw(_ url: URL, into context: CGContext, size: CGSize) throws -> Int {
        let text = try read(url)
        guard text.length > 0 else { throw ConversionError.document }
        // Use a private TextKit stack on the conversion worker, with no live text views.
        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        layout.backgroundLayoutEnabled = false
        storage.addLayoutManager(layout)
        defer { storage.removeLayoutManager(layout) }
        let body = CGRect(origin: .zero, size: size).insetBy(dx: 42, dy: 42)
        let glyphs = layout.numberOfGlyphs
        guard let appearance = NSAppearance(named: .aqua) else { throw ConversionError.document }
        var next = 0, count = 0
        while next < glyphs {
            try Task.checkCancellation()
            let container = NSTextContainer(size: body.size)
            container.lineFragmentPadding = 0
            layout.addTextContainer(container)
            let range = layout.glyphRange(for: container)
            guard range.location == next, range.length > 0 else { throw ConversionError.document }
            context.beginPDFPage(nil)
            context.setFillColor(gray: 1, alpha: 1)
            context.fill(CGRect(origin: .zero, size: size))
            NSGraphicsContext.saveGraphicsState()
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            appearance.performAsCurrentDrawingAppearance {
                layout.drawBackground(forGlyphRange: range, at: body.origin)
                layout.drawGlyphs(forGlyphRange: range, at: body.origin)
            }
            NSGraphicsContext.restoreGraphicsState()
            context.endPDFPage()
            next = NSMaxRange(range)
            count += 1
        }
        return count
    }
}
