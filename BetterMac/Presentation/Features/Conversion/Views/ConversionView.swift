import SwiftUI

struct ConversionView: View {
    @ObservedObject var conversion: FileConversion
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            DashboardCard(title: "파일 변환", symbol: "doc.badge.arrow.up", minimumHeight: 0) {
                ConversionControls(conversion: conversion)
                    .padding(16)
                    .frame(maxWidth: .infinity, minHeight: 172)
                    .background(Color.accentColor.opacity(targeted ? 0.13 : 0.035), in: RoundedRectangle(cornerRadius: 14))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14)
                            .strokeBorder(Color.accentColor.opacity(targeted ? 1 : 0.4), style: StrokeStyle(dash: [5, 5]))
                            .allowsHitTesting(false)
                    }
                    .dropDestination(for: URL.self) { urls, _ in
                        guard conversion.stage != .running, !conversion.isPicking else { return false }
                        conversion.load(urls)
                        return true
                    } isTargeted: { targeted = $0 }
                Label("이 Mac에서 처리하고 원본과 별도로 저장합니다.", systemImage: "lock")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if conversion.stage == .empty {
                DashboardCard(title: "지원하는 파일", symbol: "square.stack.3d.up", minimumHeight: 0) {
                    supported("사진", "크기 · 목표 용량 · PDF 합치기", "HEIC, HEIF, JPEG, PNG, WebP, TIFF", .photo)
                    Divider()
                    supported("문서", "PDF로 저장", "HWP·HWPX, XLSX, PPTX, DOCX는 앱 없이도 변환합니다.\n구형 XLS, PPT, DOC는 해당 Microsoft 앱이 필요합니다.", .document)
                    Divider()
                    supported("텍스트", "PDF로 저장", "ODT, RTF, TXT, MD, CSV, TSV", .other)
                    Divider()
                    supported("PDF", "페이지 추출 · 합치기 · OCR", "사진과 PDF에서 한글과 영문을 TXT로 추출합니다.", .pdf)
                    Divider()
                    supported("파일", "ZIP 압축 · 풀기 · 이름 변경", "번호를 붙인 사본을 만들고 원본을 보존합니다.", .archive)
                }
            } else if !conversion.files.isEmpty {
                DashboardCard(title: "\(conversion.combining ? "합치는 순서" : "선택한 파일") · \(conversion.files.count)개",
                              symbol: "list.number", minimumHeight: 0) {
                    if conversion.files.count > 8 {
                        ScrollView { fileList }.frame(height: 272)
                    } else { fileList }
                }
            }
        }
    }

    private func supported(_ title: String, _ action: String, _ detail: String, _ type: FileKind) -> some View {
        HStack(spacing: 10) {
            Image(systemName: type.symbol).foregroundStyle(.secondary).frame(width: 20)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(title).fontWeight(.medium)
                    Spacer()
                    Text(action).font(.callout)
                }
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var fileList: some View {
        LazyVStack(spacing: 2) {
            ForEach(conversion.files.indices, id: \.self) { index in
                let file = conversion.files[index]
                HStack {
                    Text("\(index + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        .frame(width: 24, alignment: .trailing)
                    Label(file.lastPathComponent, systemImage: FileKind.identify(file).symbol)
                        .lineLimit(1).truncationMode(.middle).help(file.path)
                    Spacer()
                    if conversion.stage == .ready {
                        if let name = conversion.previewName(index) {
                            Text("→ " + name).lineLimit(1).truncationMode(.middle).foregroundStyle(.secondary).help(name)
                        }
                        if conversion.combining || conversion.target == .rename {
                            move(index, -1, "위로")
                            move(index, 1, "아래로")
                        }
                        Button { conversion.remove(index) } label: {
                            Image(systemName: "xmark.circle").foregroundStyle(.secondary)
                                .frame(width: 26, height: 26).contentShape(Rectangle())
                        }.buttonStyle(.plain)
                            .help("목록에서 빼기").accessibilityLabel("\(file.lastPathComponent) 목록에서 빼기")
                    }
                }.frame(height: 32)
            }
        }
    }

    private func move(_ index: Int, _ direction: Int, _ title: String) -> some View {
        Button { conversion.move(index, by: direction) } label: {
            Image(systemName: direction < 0 ? "chevron.up" : "chevron.down")
                .frame(width: 26, height: 26).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel("\(conversion.files[index].lastPathComponent) \(title)")
            .disabled(!conversion.files.indices.contains(index + direction))
    }
}

struct ConversionControls: View {
    @ObservedObject var conversion: FileConversion
    var compact = false

    var body: some View {
        VStack(spacing: compact ? 10 : 15) {
            switch conversion.stage {
            case .empty:
                Button { conversion.choose() } label: {
                    VStack(spacing: 9) {
                        Image(systemName: "square.and.arrow.down").font(.title).foregroundStyle(.tint)
                        Text("사진, 문서, PDF 또는 파일을 여기에 놓으세요").font(.headline)
                        Text("파일 선택").foregroundStyle(.tint)
                    }
                    .frame(maxWidth: .infinity, minHeight: 96).contentShape(Rectangle())
                }.buttonStyle(.plain)
            case .ready:
                HStack {
                    Text(conversion.summary).font(.headline)
                    Text(conversion.size).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Picker("작업", selection: $conversion.target) {
                        if conversion.selection.onlyPhotos {
                            Text("사진 변환 · 압축").tag(conversion.photoTarget)
                        }
                        if conversion.selection.supportsPDF {
                            Text(conversion.selection.extracting ? "페이지 추출" : "PDF 저장 · 합치기").tag(ConversionTarget.pdf)
                        }
                        if conversion.selection.supportsOCR { Text("문자 추출 (OCR)").tag(ConversionTarget.ocr) }
                        if conversion.selection.kinds == [.archive] { Text("ZIP 압축 풀기").tag(ConversionTarget.unzip) }
                        Text("ZIP 압축").tag(ConversionTarget.zip)
                        Text("이름 일괄 변경").tag(ConversionTarget.rename)
                    }.labelsHidden().fixedSize()
                    Button("다시 선택") { conversion.choose() }
                }
                destination
                if !compact { ConversionOptions(conversion: conversion) }
                if let issue = conversion.validation {
                    Text(issue).font(.caption).foregroundStyle(.secondary).lineLimit(compact ? 1 : nil).help(issue)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Button { conversion.choose(directory: true) } label: {
                        Label(conversion.folder == .downloadsDirectory ? "다운로드" : conversion.folder.lastPathComponent, systemImage: "folder")
                            .lineLimit(1).truncationMode(.middle)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                    .help(conversion.folder.path).buttonStyle(.plain)
                    Spacer()
                    Button("취소") { conversion.cancel() }
                        .help("파일 선택을 비웁니다. 원본은 그대로 유지됩니다.")
                    Button(conversion.command) { conversion.start() }
                        .buttonStyle(.borderedProminent).disabled(conversion.validation != nil)
                }.controlSize(.large)
            case .running:
                HStack {
                    Text("\(conversion.command) 중").font(.headline)
                    Spacer()
                    Text("\(conversion.processed) / \(conversion.files.count)").monospacedDigit()
                }
                ProgressView(value: Double(conversion.processed), total: Double(max(conversion.files.count, 1)))
                HStack {
                    Text("\(conversion.current) → \(conversion.target.title)").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button(conversion.cancelling ? "취소 중…" : "취소") { conversion.cancel() }
                        .disabled(conversion.cancelling)
                }
            case .finished:
                let count = conversion.results.count
                HStack(spacing: 10) {
                    Image(systemName: conversion.message == nil ? "checkmark.circle.fill" : "exclamationmark.circle")
                        .foregroundStyle(conversion.message == nil ? Color.mint : .orange).font(.title)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(count > 0 ? "\(conversion.target.title) \(count)개 저장 완료" : "저장한 파일이 없습니다").font(.headline)
                        if count > 0 && conversion.target != .unzip {
                            Text(conversion.size).foregroundStyle(.secondary).lineLimit(1)
                                .help(conversion.folder.path)
                        }
                    }
                    Spacer()
                }
                HStack {
                    Button("새 변환") { conversion.reset() }
                    Spacer()
                    if count > 0 {
                        if conversion.target == .pdf, let pdf = conversion.results.first {
                            Button(count == 1 ? "PDF 열기" : "첫 PDF 열기") { NSWorkspace.shared.open(pdf) }
                        }
                        if conversion.target == .pdf {
                            Button { conversion.copyResults() } label: { Image(systemName: "doc.on.doc") }
                                .help("모두 복사").accessibilityLabel("모두 복사")
                        } else {
                            Button("모두 복사") { conversion.copyResults() }
                        }
                        Button("Finder에서 보기") { NSWorkspace.shared.activateFileViewerSelecting(conversion.results) }
                            .buttonStyle(.borderedProminent)
                    }
                }.controlSize(.large)
            }
            if conversion.stage == .finished, conversion.usedEmbedded, conversion.message == nil {
                Text("내장 엔진 · 차트 수치와 색상, 글꼴, 쪽 나눔을 원본과 비교하세요.")
                    .foregroundStyle(.secondary).font(.caption)
            }
            if conversion.stage == .finished && !conversion.retryable.isEmpty {
                Button("내장 엔진으로 다시 시도") { conversion.retryEmbedded() }
                    .help("내보내지 못한 문서만 다시 처리합니다. 서식이 달라질 수 있습니다.")
            }
            if let message = conversion.message {
                Text(message).font(.callout).foregroundStyle(.orange).lineLimit(compact ? 2 : nil).help(message)
            }
        }
        .disabled(conversion.isPicking || !conversion.enabled)
    }

    @ViewBuilder private var destination: some View {
        if conversion.target == .rename {
            HStack {
                TextField("파일 이름", text: $conversion.prefix).textFieldStyle(.roundedBorder)
                    .accessibilityLabel("공통 이름")
                Text("시작 번호")
                TextField("1", text: $conversion.firstNumber).textFieldStyle(.roundedBorder)
                    .accessibilityLabel("시작 번호").frame(width: 72)
            }
        } else if case .image = conversion.target {
            Picker("저장 형식", selection: $conversion.target) {
                ForEach(PhotoFormat.allCases, id: \.self) { format in
                    Text(format.rawValue).tag(ConversionTarget.image(format))
                }
            }.pickerStyle(.segmented).labelsHidden().controlSize(.large)
        } else if conversion.target != .pdf {
            Label(conversion.target == .ocr ? "한글 · 영어 → TXT" : (conversion.target == .zip ? "ZIP 한 개로 저장" : "파일별 새 폴더에 풀기"),
                  systemImage: conversion.target == .ocr ? "text.viewfinder" : "doc.zipper")
                .frame(maxWidth: .infinity, alignment: .leading)
        } else if conversion.selection.extracting {
            HStack {
                Text("추출할 페이지")
                TextField("예: 1-3, 5", text: $conversion.pages).textFieldStyle(.roundedBorder)
                    .accessibilityLabel("추출할 페이지")
            }
        } else if conversion.selection.requiresMerge {
            Label("목록 순서대로 PDF 한 개로 저장합니다.", systemImage: "doc.on.doc")
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            HStack {
                Label(conversion.combining ? "\(conversion.files.count)개 → PDF 한 개" : "PDF로 저장", systemImage: "doc.richtext")
                Spacer()
                if conversion.selection.usesPaper { ConversionOptions.paperPicker($conversion.paper) }
            }
        }
    }
}
