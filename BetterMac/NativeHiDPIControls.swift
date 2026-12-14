import SwiftUI

struct NativeHiDPIControls: View {
    @EnvironmentObject private var model: AppModel
    let display: DisplaySnapshot
    let catalog: DisplayModeCatalog
    @State private var expanded = false
    @State private var width = ""
    @State private var pending: PendingChange?

    private struct PendingChange: Identifiable {
        let id = UUID()
        let display: DisplaySnapshot
        let size: DisplaySize
        let action: NativeDisplayModel.Action
    }

    private var aspect: DisplaySize { display.panelSize ?? catalog.current.logical }
    private var requested: DisplaySize? {
        guard let value = Int(width) else { return nil }
        // Existing macOS modes are valid even outside the custom backing-store budget.
        if value == catalog.current.logical.width, catalog.current.isHiDPI {
            return catalog.current.logical
        }
        return aspect.scaled(to: value)
    }

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    TextField("가로", text: $width)
                        .frame(width: 72).multilineTextAlignment(.trailing).accessibilityLabel("가로 해상도")
                    Text(verbatim: requested.map { "× \($0.height)" } ?? "× —").monospacedDigit()
                    Menu("화면 크기") {
                        ForEach([1280, 1440, 1600, 1680, 1920, 2048, 2304, 2560, 2880, 3008, 3072], id: \.self) { w in
                            if let size = aspect.scaled(to: w) {
                                Button(size.title) { width = String(w) }
                            }
                        }
                    }
                    .fixedSize()
                    Spacer(minLength: 0)
                }
                if let size = requested {
                    if let mode = catalog.nativeHiDPI(for: size) {
                        if mode == catalog.current {
                            Label("사용 중 · \(mode.rateTitle) · 직접 출력", systemImage: "checkmark.circle")
                                .foregroundStyle(.tint)
                        } else {
                            Text("macOS 지원 모드 · \(mode.rateTitle) · \(mode.pixels.title) 렌더링")
                            Button("15초 미리보기") { model.previewDisplay(display, mode: mode) }
                                .buttonStyle(.borderedProminent)
                        }
                    } else {
                        unavailable(size)
                    }
                } else {
                    Text("각 변은 600~3072, 전체 면적은 3072 × 1728 픽셀 이내로 입력하세요.")
                }
                registrationStatus
            }
            .font(.callout).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
        } label: {
            Label("네이티브 HiDPI", systemImage: "display").font(.headline)
        }
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.7), in: RoundedRectangle(cornerRadius: 9))
        .onAppear {
            guard width.isEmpty else { return }
            if case .managed(let size) = display.registration {
                width = String(size.width)
            } else {
                width = String(catalog.current.logical.width)
            }
        }
        .alert(item: $pending) { change in
            let install = change.action == .install
            let title = install ? "네이티브 HiDPI를 등록할까요?" : "HiDPI 등록을 해제할까요?"
            let detail = install ? "재연결 또는 재시동 후에도 macOS가 이 모드를 제공하지 않을 수 있습니다." :
                "BetterMac으로 등록한 파일만 제거합니다. 재연결 또는 재시동 후 반영됩니다."
            return Alert(title: Text(title),
                         message: Text("\(change.display.name) · \(change.size.title)\n같은 모델의 모든 모니터에 적용되며 관리자 인증이 필요합니다. \(detail)"),
                         primaryButton: .default(Text(install ? "등록" : "등록 해제")) {
                             model.changeDisplayProfile(change.display, size: change.size, action: change.action)
                         }, secondaryButton: .cancel(Text("취소")))
        }
    }

    @ViewBuilder private func unavailable(_ size: DisplaySize) -> some View {
        if let panel = display.panelSize, !size.fits(panel) {
            Text("패널 해상도(\(panel.title))를 초과합니다. 이 크기는 macOS 지원 목록에 없습니다.")
        } else if display.panelSize == nil || display.nativeModel == nil {
            Text("패널 정보를 확인할 수 없어 macOS가 제공하는 모드만 사용할 수 있습니다.")
        } else if display.registration == .absent {
            Text("macOS 지원 목록에 없습니다. 이 모델에 추가 모드 한 개를 요청할 수 있습니다.")
            Button("네이티브 모드 등록…") {
                pending = PendingChange(display: display, size: size, action: .install)
            }
        } else {
            Text("이 크기는 현재 macOS 지원 목록에 없습니다.")
        }
        if display.allowsVirtual {
            DisclosureGroup("가상 미러링 옵션") {
                VStack(alignment: .leading, spacing: 8) {
                    Text("시스템 설정에 가상 화면 한 대가 추가됩니다. 60 Hz를 요청하며 HDR과 창 배치가 달라질 수 있습니다. 앱을 종료하면 해제됩니다.")
                        .foregroundStyle(.secondary)
                    Button("15초 가상 미러링 미리보기") {
                        model.previewVirtualHiDPI(display, width: size.width)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(.top, 6)
            }
        }
    }

    @ViewBuilder private var registrationStatus: some View {
        switch display.registration {
        case .absent:
            EmptyView()
        case .conflict:
            Text("기존 디스플레이 설정 파일이 있어 새로 등록할 수 없습니다.").foregroundStyle(.secondary)
        case .managed(let size):
            Divider()
            Text("BetterMac 등록 · \(size.title)")
            if catalog.nativeHiDPI(for: size) == nil {
                Text("아직 macOS 지원 목록에 없습니다. 모니터를 다시 연결한 뒤 확인하세요.").foregroundStyle(.secondary)
            }
            HStack {
                Button("다시 확인") { model.reloadDisplays() }
                Button("등록 해제…") {
                    pending = PendingChange(display: display, size: size, action: .remove)
                }
            }
        }
    }
}
