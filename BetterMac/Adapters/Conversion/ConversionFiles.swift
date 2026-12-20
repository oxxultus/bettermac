import Foundation
import UniformTypeIdentifiers

enum ConversionError: LocalizedError {
    case input, unsupported(String), unavailable, document, pdf, range, save, naming
    case tool(String), nativeExport(String)

    var errorDescription: String? {
        switch self {
        case .tool(let reason), .nativeExport(let reason): reason
        case .input: "한 번에 이 Mac의 파일을 1~500개 선택하세요."
        case .unsupported(let name): "\(name) · 지원하지 않는 형식입니다. 파일 목록을 확인하세요."
        case .unavailable: "읽을 수 있는 일반 파일을 선택하세요."
        case .document: "문서를 열 수 없습니다. 본문이 있는 32MB 이하의 문서를 선택하세요."
        case .pdf: "PDF를 열 수 없습니다. 잠금과 복사·인쇄 권한을 확인하세요."
        case .range: "페이지 범위를 확인하세요. 예: 1-3, 5"
        case .save: "PDF를 저장하지 못했습니다. 저장 위치와 여유 공간을 확인하세요."
        case .naming: "같은 이름의 파일이 너무 많습니다. 다른 폴더를 선택하세요."
        }
    }
}

enum FileKind: String {
    case photo = "사진", document = "문서", pdf = "PDF", archive = "ZIP", other = "파일"

    static let documentExtensions = ["txt", "md", "csv", "tsv", "rtf", "odt"]

    static func identify(_ url: URL) -> FileKind {
        let ext = url.pathExtension.lowercased()
        if ext == "pdf" { return .pdf }
        if ext == "zip" { return .archive }
        if NativeDocument(url) != nil || documentExtensions.contains(ext) { return .document }
        if let type = UTType(filenameExtension: ext), PhotoEncoder.inputs.contains(where: { type.conforms(to: $0) }) {
            return .photo
        }
        return .other
    }

    var symbol: String {
        switch self {
        case .photo: "photo"
        case .document: "doc.text"
        case .pdf: "doc.richtext"
        case .archive: "doc.zipper"
        case .other: "doc"
        }
    }
}

struct FileSelection {
    var files: [URL] = []
    private(set) var kinds: Set<FileKind> = []

    init() {}

    init(_ urls: [URL]) throws {
        guard (1...500).contains(urls.count), urls.allSatisfy(\.isFileURL) else { throw ConversionError.input }
        kinds = Set(urls.map(FileKind.identify))
        files = urls
    }

    var onlyPhotos: Bool { kinds == [.photo] }
    var supportsPDF: Bool { kinds.isDisjoint(with: [.archive, .other]) }
    var supportsOCR: Bool { kinds.isSubset(of: [.photo, .pdf]) }
    var nativeDocuments: Set<NativeDocument> { Set(files.compactMap(NativeDocument.init)) }
    var legacyApps: Set<NativeDocument> { Set(files.filter(NativeDocument.isLegacy).compactMap(NativeDocument.init)) }
    var usesPaper: Bool { files.contains { NativeDocument($0) == nil && FileKind.identify($0) != .pdf } }
    var extracting: Bool { kinds == [.pdf] && files.count == 1 }
    var requiresMerge: Bool { kinds.contains(.pdf) && files.count > 1 }

    static func hint(for urls: [URL]) -> String {
        guard let input = try? FileSelection(urls) else { return "지원 형식 확인" }
        if input.kinds == [.archive] { return "ZIP 압축 풀기" }
        if !input.supportsPDF { return "ZIP 압축 · 이름 변경" }
        if input.onlyPhotos { return urls.count > 1 ? "사진 합치기 · 압축 · OCR" : "크기 · 압축 · OCR" }
        if input.extracting { return "페이지 추출" }
        return input.files.count > 1 ? "PDF로 합치기" : "PDF로 변환"
    }
}

enum ConversionFiles {
    static func save(_ input: URL, suffix: String, folder: URL, label: String = "",
                     write: (URL) throws -> Void) throws -> URL {
        guard folder.isFileURL else { throw ConversionError.unavailable }
        let base = input.deletingPathExtension().lastPathComponent + label
        for index in 1...9999 {
            try Task.checkCancellation()
            let name = index == 1 ? base : "\(base) \(index)"
            let file = folder.appendingPathComponent(name)
            let output = suffix.isEmpty ? file : file.appendingPathExtension(suffix)
            do {
                try write(output)
                return output
            } catch CocoaError.fileWriteFileExists { continue }
        }
        throw ConversionError.naming
    }
}
