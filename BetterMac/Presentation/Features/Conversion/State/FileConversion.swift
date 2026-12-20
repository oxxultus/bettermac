import AppKit
import SwiftUI

enum ConversionTarget: Hashable {
    case image(PhotoFormat), pdf

    var title: String {
        switch self {
        case .image(let format): format.rawValue
        case .pdf: "PDF"
        }
    }
}

@MainActor
final class FileConversion: ObservableObject {
    enum Stage { case empty, ready, running, finished }
    enum Resize: String, CaseIterable { case original = "원본", edge = "긴 변", percent = "비율" }

    @Published private(set) var stage: Stage = .empty
    @Published private(set) var selection = FileSelection()
    @Published private(set) var results: [URL] = []
    @Published private(set) var message: String?
    @Published private(set) var current = ""
    @Published private(set) var processed = 0
    @Published private(set) var folder = URL.downloadsDirectory
    @Published private(set) var isPicking = false
    @Published private(set) var enabled = true
    @Published private(set) var cancelling = false
    @Published private(set) var pageCount: Int?
    @Published private var pixels: (width: Int, height: Int)?
    @Published private var inputBytes: Int64?
    @Published private var outputBytes: Int64?
    @Published var target = ConversionTarget.image(.jpeg)
    @Published var resize = Resize.original
    @Published var longEdge = "1920"
    @Published var percent = "50"
    @Published var quality = 90.0
    @Published var paper = PaperSize.a4
    @Published var merge = false
    @Published var pages = ""

    private var discardAfterCancel = false
    private var operation: Task<Void, Never>?
    private var batch = UUID()

    var files: [URL] { selection.files }
    var combining: Bool { target == .pdf && files.count > 1 && (merge || selection.requiresMerge) }
    var summary: String {
        if selection.extracting { return pageCount.map { "PDF · \($0)쪽" } ?? "PDF" }
        let name = selection.kinds.count == 1 ? selection.kinds.first?.rawValue : nil
        return "\(name ?? "파일") \(files.count)개"
    }

    var size: String {
        func label(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .file) }
        guard let outputBytes else { return inputBytes.map(label) ?? "" }
        guard let inputBytes, inputBytes > 0, message == nil else { return label(outputBytes) }
        let saving = Int(((1 - Double(outputBytes) / Double(inputBytes)) * 100).rounded())
        return "\(label(inputBytes)) → \(label(outputBytes))" + (saving > 0 ? " · \(saving)% 감소" : "")
    }

    var dimensions: String? {
        guard let pixels else { return nil }
        let original = "\(pixels.width) × \(pixels.height)"
        guard resize != .original, validation == nil else { return "원본 \(original) px" }
        let longest = max(pixels.width, pixels.height)
        let edge = resize == .edge ? Int(longEdge) ?? longest : longest * (Int(percent) ?? 100) / 100
        let scale = min(1, Double(max(1, edge)) / Double(longest))
        let w = max(1, Int((Double(pixels.width) * scale).rounded()))
        let h = max(1, Int((Double(pixels.height) * scale).rounded()))
        return "\(original) → 약 \(w) × \(h) px"
    }

    var validation: String? {
        if selection.extracting {
            guard let pageCount else { return "페이지 확인 중" }
            if pageCount == 0 { return ConversionError.pdf.localizedDescription }
            if pages.isEmpty { return "추출할 페이지를 입력하세요. 예: 1-3, 5" }
            if (try? PDFExporter.pageRanges(pages, count: pageCount)) == nil { return ConversionError.range.localizedDescription }
        } else if target != .pdf {
            if resize == .edge && !(1...16383).contains(Int(longEdge) ?? 0) { return "긴 변은 1~16,383px로 입력하세요." }
            if resize == .percent && !(1...100).contains(Int(percent) ?? 0) { return "비율은 1~100%로 입력하세요." }
        }
        return nil
    }

    func choose(directory: Bool = false) {
        guard enabled, !isPicking, stage != .running else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directory
        panel.canChooseFiles = !directory
        panel.allowsMultipleSelection = !directory
        if !directory { panel.allowedContentTypes = FileKind.inputs }
        panel.prompt = directory ? "여기에 저장" : "파일 선택"
        isPicking = true
        NSApp.activate(ignoringOtherApps: true)
        panel.begin { [weak self] response in
            guard let self else { return }
            defer { self.isPicking = false }
            guard self.enabled, response == .OK, let url = panel.url else { return }
            if directory { self.folder = url }
            else { self.load(panel.urls) }
        }
    }

    func load(_ urls: [URL]) {
        guard enabled, stage != .running else { return }
        reset()
        do { selection = try FileSelection(urls) }
        catch { message = error.localizedDescription; return }
        if selection.onlyPhotos {
            if urls.allSatisfy({ $0.pathExtension.lowercased() == "png" }) { target = .image(.png) }
            else if urls.allSatisfy({ $0.pathExtension.lowercased() == "webp" }) { target = .image(.webP) }
            else { target = .image(.jpeg) }
        } else { target = .pdf }
        merge = selection.onlyPhotos || selection.requiresMerge || selection.kinds.count > 1
        stage = .ready
        readInfo(urls, extracting: selection.extracting)
    }

    func move(_ index: Int, by offset: Int) {
        guard stage == .ready, files.indices.contains(index), files.indices.contains(index + offset) else { return }
        selection.files.swapAt(index, index + offset)
    }

    func remove(_ index: Int) {
        guard stage == .ready, files.indices.contains(index) else { return }
        var remaining = files
        remaining.remove(at: index)
        guard !remaining.isEmpty else { cancel(); return }
        let wasPhotos = selection.onlyPhotos, previous = target, combined = merge
        load(remaining)
        if wasPhotos { target = previous }
        if wasPhotos || !selection.onlyPhotos { merge = combined }
    }

    private func readInfo(_ urls: [URL], extracting: Bool = false, output: Bool = false) {
        let token = batch
        let preview = !output && selection.onlyPhotos && urls.count == 1
        Task {
            let info = await Task.detached(priority: .utility) {
                let size = urls.reduce(Int64(0)) { total, url in
                    total + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                }
                var pixels: (width: Int, height: Int)?
                if preview, let first = urls.first, let image = try? PhotoEncoder.inspect(first) {
                    pixels = (image.width, image.height)
                }
                guard extracting, let first = urls.first,
                      (try? first.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true,
                      let pdf = CGPDFDocument(first as CFURL),
                      pdf.isUnlocked, pdf.allowsCopying, pdf.allowsPrinting else { return (size, 0, pixels) }
                return (size, pdf.numberOfPages, pixels)
            }.value
            guard token == batch else { return }
            if output { outputBytes = info.0 } else { inputBytes = info.0 }
            if extracting { pageCount = info.1 }
            if preview { pixels = info.2 }
        }
    }

    func start() {
        guard enabled, stage == .ready, !files.isEmpty, !isPicking, validation == nil else { return }
        stage = .running
        message = nil
        let groups = combining ? [files] : files.map { [$0] }
        let directory = folder, output = target, sheet = paper, token = batch
        let ranges = selection.extracting ? pages : nil
        let edge = resize == .edge ? Int(longEdge) : nil
        let scale = resize == .percent ? Int(percent) ?? 100 : 100
        let compression = Int(quality)
        operation = Task { [self] in
            var failures = 0
            var reason: String?
            for group in groups {
                guard !Task.isCancelled, let first = group.first else { break }
                current = first.lastPathComponent
                let worker = Task.detached(priority: .userInitiated) { [self] in
                    try autoreleasepool {
                        switch output {
                        case .image(let format):
                            return try PhotoEncoder.convert(first, to: format, in: directory, maxEdge: edge,
                                                            percent: scale, quality: compression)
                        case .pdf:
                            return try PDFExporter.export(group, in: directory, paper: sheet, pages: ranges) { index in
                                guard group.count > 1 else { return }
                                Task { @MainActor [weak self] in
                                    guard let self, self.batch == token, self.stage == .running else { return }
                                    self.current = group[index].lastPathComponent
                                    self.processed = index
                                }
                            }
                        }
                    }
                }
                let result = await withTaskCancellationHandler { await worker.result } onCancel: { worker.cancel() }
                switch result {
                case .success(let saved): results.append(saved)
                case .failure(let error):
                    if !(error is CancellationError) {
                        failures += 1
                        let name = group.count == 1 ? first.lastPathComponent : "PDF 합치기"
                        if reason == nil { reason = "\(name) · \(error.localizedDescription)" }
                    }
                }
                processed = group.count > 1 ? group.count : processed + 1
            }
            operation = nil
            cancelling = false
            if discardAfterCancel { discardAfterCancel = false; reset(); return }
            if Task.isCancelled { message = "변환을 취소했습니다. 이미 저장된 파일은 유지됩니다." }
            else if let reason { message = "\(failures)건 실패 · \(reason)" }
            stage = .finished
            if !results.isEmpty { readInfo(results, output: true) }
        }
    }

    func cancel() {
        if let operation {
            cancelling = true
            operation.cancel()
        } else {
            reset()
        }
    }

    func reset() {
        guard operation == nil else { return }
        batch = UUID()
        selection = FileSelection()
        results = []
        pixels = nil
        inputBytes = nil
        outputBytes = nil
        pageCount = nil
        pages = ""
        message = nil
        current = ""
        processed = 0
        stage = .empty
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        if !value { discardAfterCancel = operation != nil; cancel(); reset() }
    }

    func copyResults() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects(results as [NSURL])
    }
}
