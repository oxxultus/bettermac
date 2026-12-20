import AppKit
import SwiftUI

@MainActor
final class PhotoConversion: ObservableObject {
    enum Stage { case empty, ready, running, finished }

    @Published private(set) var stage: Stage = .empty
    @Published private(set) var files: [URL] = []
    @Published private(set) var results: [URL] = []
    @Published private(set) var message: String?
    @Published private(set) var current = ""
    @Published private(set) var processed = 0
    @Published private(set) var size = ""
    @Published private(set) var folder = URL.downloadsDirectory
    @Published private(set) var isPicking = false
    @Published var format = PhotoFormat.jpeg
    @Published private(set) var enabled = true
    private var discardAfterCancel = false
    private var operation: Task<Void, Never>?

    var summary: String {
        let suffix = files.first?.pathExtension.uppercased() ?? ""
        let kind = files.allSatisfy { $0.pathExtension.uppercased() == suffix } ? suffix : ""
        return "\(kind.isEmpty ? "" : kind + " ")사진 \(files.count)개"
    }

    func choose(directory: Bool = false) {
        guard enabled, !isPicking, stage != .running else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = directory
        panel.canChooseFiles = !directory
        panel.allowsMultipleSelection = !directory
        if !directory { panel.allowedContentTypes = PhotoEncoder.inputs }
        panel.prompt = directory ? "여기에 저장" : "사진 선택"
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
        guard !urls.isEmpty, urls.count <= 500, urls.allSatisfy({ $0.isFileURL }) else {
            message = "한 번에 이 Mac의 사진을 1~500개 선택하세요."
            return
        }
        reset()
        files = urls
        stage = .ready
        updateSize(of: files)
    }

    private func updateSize(of urls: [URL]) {
        Task {
            let bytes = await Task.detached(priority: .utility) {
                urls.reduce(Int64(0)) { total, url in
                    total + Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                }
            }.value
            guard urls == (stage == .finished ? results : files) else { return }
            size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
        }
    }

    func start() {
        guard enabled, stage == .ready, !files.isEmpty, !isPicking else { return }
        stage = .running
        message = nil
        let inputs = files, directory = folder, target = format
        operation = Task {
            var failures = 0
            var reason: String?
            for url in inputs {
                guard !Task.isCancelled else { break }
                current = url.lastPathComponent
                let worker = Task.detached(priority: .userInitiated) {
                    try autoreleasepool { try PhotoEncoder.convert(url, to: target, in: directory) }
                }
                let result = await withTaskCancellationHandler { await worker.result } onCancel: { worker.cancel() }
                switch result {
                case .success(let saved): results.append(saved)
                case .failure(let error):
                    if !(error is CancellationError) {
                        failures += 1
                        if reason == nil { reason = "\(url.lastPathComponent) · \(error.localizedDescription)" }
                    }
                }
                processed += 1
            }
            operation = nil
            if discardAfterCancel { discardAfterCancel = false; reset(); return }
            if Task.isCancelled { message = "변환을 취소했습니다. 이미 저장된 파일은 유지됩니다." }
            else if let reason { message = "\(failures)개 실패 · \(reason)" }
            size = ""
            stage = .finished
            if !results.isEmpty { updateSize(of: results) }
        }
    }

    func cancel() { operation?.cancel() }

    func reset() {
        guard operation == nil else { return }
        files = []
        results = []
        size = ""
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
