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
                    supported("사진", "크기 조절 · 압축 · 형식 변경", "HEIC, HEIF, JPEG, PNG, WebP, TIFF", .photo)
                    Divider()
                    supported("문서", "PDF로 저장", "DOCX, DOC, ODT, RTF, TXT, MD, CSV, TSV", .document)
                    Divider()
                    supported("PDF", "페이지 추출 · 여러 파일 합치기", "사진과 문서를 함께 넣어도 됩니다.", .pdf)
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
                    Label(file.lastPathComponent, systemImage: FileKind.identify(file)?.symbol ?? "doc")
                        .lineLimit(1).truncationMode(.middle).help(file.path)
                    Spacer()
                    if conversion.stage == .ready {
                        if conversion.combining {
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
                        Text("사진, 문서 또는 PDF를 여기에 놓으세요").font(.headline)
                        Text("파일 선택").foregroundStyle(.tint)
                    }
                    .frame(maxWidth: .infinity, minHeight: 96).contentShape(Rectangle())
                }.buttonStyle(.plain)
            case .ready:
                HStack {
                    Text(conversion.summary).font(.headline)
                    Text(conversion.size).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Button("다시 선택") { conversion.choose() }
                }
                destination
                if !compact { ConversionOptions(conversion: conversion) }
                if let issue = conversion.validation {
                    Text(issue).font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .leading)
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
                    Button(actionTitle) { conversion.start() }
                        .buttonStyle(.borderedProminent).disabled(conversion.validation != nil)
                }.controlSize(.large)
            case .running:
                HStack {
                    Text(conversion.combining ? "PDF 합치는 중" : "파일 변환 중").font(.headline)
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
                        if count > 0 {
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
                        Button("모두 복사") { conversion.copyResults() }
                        Button("Finder에서 보기") { NSWorkspace.shared.activateFileViewerSelecting(conversion.results) }
                            .buttonStyle(.borderedProminent)
                    }
                }.controlSize(.large)
            }
            if let message = conversion.message {
                Text(message).font(.callout).foregroundStyle(.orange).lineLimit(compact ? 2 : nil).help(message)
            }
        }
        .disabled(conversion.isPicking || !conversion.enabled)
    }

    private var actionTitle: String {
        if conversion.selection.extracting { return "페이지 추출" }
        if conversion.combining { return "PDF로 합치기" }
        return "\(conversion.files.count)개 변환"
    }

    @ViewBuilder private var destination: some View {
        if conversion.selection.onlyPhotos {
            Picker("저장 형식", selection: $conversion.target) {
                ForEach(PhotoFormat.allCases, id: \.self) { format in
                    Text(format.rawValue).tag(ConversionTarget.image(format))
                }
                Text("PDF").tag(ConversionTarget.pdf)
            }.pickerStyle(.segmented).labelsHidden().controlSize(.large)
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
                Label("PDF로 저장", systemImage: "doc.richtext")
                Spacer()
                ConversionOptions.paperPicker($conversion.paper)
            }
        }
    }
}
