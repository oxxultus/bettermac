import SwiftUI

struct ConversionView: View {
    @ObservedObject var photos: PhotoConversion
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            DashboardCard(title: "사진 변환", symbol: "photo.on.rectangle.angled", minimumHeight: 0) {
                ConversionControls(photos: photos)
                    .padding(12)
                    .frame(maxWidth: .infinity, minHeight: 172)
                    .background(Color.accentColor.opacity(targeted ? 0.16 : 0.035), in: RoundedRectangle(cornerRadius: 14))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14)
                            .strokeBorder(Color.accentColor.opacity(targeted ? 1 : 0.5), style: StrokeStyle(dash: [5, 5]))
                    }
                    .dropDestination(for: URL.self) { urls, _ in
                        guard photos.stage != .running else { return false }
                        photos.load(urls)
                        return true
                    } isTargeted: { targeted = $0 }
                Text("HEIC, HEIF, JPEG, PNG, WebP, TIFF 단일 사진을 지원합니다. 원본은 유지하고 위치 정보 등 원본 메타데이터는 복사하지 않습니다.")
                    .font(.callout).foregroundStyle(.secondary)
            }
            if !photos.files.isEmpty {
                DashboardCard(title: "선택한 사진 \(photos.files.count)개", symbol: "photo.stack", minimumHeight: 0) {
                    ForEach(Array(photos.files.prefix(10).enumerated()), id: \.offset) { _, file in
                        Label(file.lastPathComponent, systemImage: "photo").lineLimit(1).truncationMode(.middle)
                    }
                    if photos.files.count > 10 { Text("외 \(photos.files.count - 10)개").foregroundStyle(.secondary) }
                }
            }
        }
    }
}

struct ConversionControls: View {
    @ObservedObject var photos: PhotoConversion
    var compact = false

    var body: some View {
        VStack(spacing: compact ? 11 : 16) {
            switch photos.stage {
            case .empty:
                Button { photos.choose() } label: {
                    VStack(spacing: 8) {
                        Image(systemName: "square.and.arrow.down").font(.title).foregroundStyle(.tint)
                        Text("여기에 사진 놓기").font(.headline)
                        Text("사진 선택").foregroundStyle(.tint)
                    }
                    .frame(maxWidth: .infinity, minHeight: 88).contentShape(Rectangle())
                }.buttonStyle(.plain)
            case .ready:
                HStack {
                    Text(photos.summary).lineLimit(1)
                    Spacer()
                    Text(photos.size).foregroundStyle(.secondary)
                    if !compact { Button("다시 선택") { photos.choose() } }
                }
                HStack(spacing: 6) {
                    ForEach(PhotoFormat.allCases, id: \.self) { format in
                        let selected = format == photos.format
                        Button {
                            photos.format = format
                        } label: {
                            Text(format.rawValue).fontWeight(selected ? .semibold : .regular)
                                .frame(maxWidth: .infinity).frame(height: 33)
                                .background(selected ? Color.accentColor : .primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 9))
                                .foregroundStyle(selected ? MacLook.shared.tint.ink : .primary)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                HStack {
                    Button { photos.choose(directory: true) } label: {
                        Label(photos.folder == .downloadsDirectory ? "다운로드" : photos.folder.lastPathComponent, systemImage: "folder")
                            .lineLimit(1).truncationMode(.middle)
                        Image(systemName: "chevron.up.chevron.down").font(.caption2)
                    }
                    .help(photos.folder.path).buttonStyle(.plain)
                    Spacer()
                    Button("\(photos.files.count)개 변환") { photos.start() }
                        .controlSize(.large).buttonStyle(.borderedProminent)
                }
            case .running:
                HStack {
                    Text("사진 변환 중").font(.headline)
                    Spacer()
                    Text("\(photos.processed) / \(photos.files.count)").monospacedDigit()
                }
                ProgressView(value: Double(photos.processed), total: Double(max(photos.files.count, 1)))
                HStack {
                    Text("\(photos.current) → \(photos.format.rawValue)").foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Button("취소") { photos.cancel() }
                }
            case .finished:
                let count = photos.results.count
                HStack(spacing: 12) {
                    Image(systemName: photos.message == nil ? "checkmark.circle.fill" : "exclamationmark.circle")
                        .foregroundStyle(photos.message == nil ? Color.mint : .orange).font(.title)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(count > 0 ? "\(photos.format.rawValue) \(count)개 저장 완료" : "저장한 사진이 없습니다").font(.headline)
                        if count > 0 { Text("\(photos.folder.lastPathComponent) · \(photos.size)").foregroundStyle(.secondary).lineLimit(1) }
                    }
                    Spacer()
                }
                HStack {
                    Button("새 변환") { photos.reset() }
                    Spacer()
                    if count > 0 {
                        Button("모두 복사") { photos.copyResults() }
                        Button("Finder에서 보기") { NSWorkspace.shared.activateFileViewerSelecting(photos.results) }
                            .buttonStyle(.borderedProminent)
                    }
                }.controlSize(.large)
            }
            if let message = photos.message {
                Text(message).font(.callout).foregroundStyle(.orange).lineLimit(compact ? 2 : nil).help(message)
            }
        }
        .disabled(photos.isPicking || !photos.enabled)
    }
}

struct ConversionSummary: View {
    @ObservedObject var photos: PhotoConversion
    let compact: Bool
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SummaryHeading(item: .conversion, title: "파일 변환", color: .accentColor)
            Spacer(minLength: 0)
            HStack(spacing: 12) {
                if !compact { Image(systemName: "photo.stack").font(.largeTitle).foregroundStyle(.tint) }
                VStack(alignment: .leading, spacing: 5) {
                    switch photos.stage {
                    case .empty: Text("JPEG · PNG · WebP").font(.callout)
                    case .running: Text("변환 중  \(photos.processed) / \(photos.files.count)")
                    case .ready: Text(photos.summary).lineLimit(1)
                    case .finished: Text("\(photos.results.count)개 저장")
                    }
                    if photos.stage == .running {
                        ProgressView(value: Double(photos.processed), total: Double(max(1, photos.files.count)))
                    }
                }
            }
            Spacer(minLength: 0)
            Button(photos.stage == .empty ? "사진 선택" : "변환 열기") {
                open()
                if photos.stage == .empty { photos.choose() }
            }
        }.summarySurface()
    }
}
