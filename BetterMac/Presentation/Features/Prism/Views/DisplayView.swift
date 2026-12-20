import SwiftUI

struct DisplayConfirmation: View {
    @EnvironmentObject private var model: AppModel
    let trial: DisplayPreview

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "display").font(.largeTitle).foregroundStyle(.tint)
            Text("이 화면 설정을 유지할까요?").font(.title2.bold())
            Text(trial.original.name + " · " + trial.title).multilineTextAlignment(.center)
            Text(trial.source == nil ? "유지하면 macOS에 화면 모드를 저장합니다." : "앱을 종료하면 가상 미러링이 해제됩니다.")
                .font(.callout).foregroundStyle(.secondary)
            if case .confirming(let deadline) = trial.phase {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = max(0, Int(ceil(deadline.timeIntervalSince(context.date))))
                    Text("\(seconds)초 후 이전 설정으로 복구를 시도합니다.")
                        .monospacedDigit().foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 12) {
                Button("되돌리기") { model.restoreDisplay() }.keyboardShortcut(.cancelAction)
                Button("유지") { model.keepDisplay(trial.id) }.buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
        .padding(28).frame(width: 400)
        .interactiveDismissDisabled()
    }
}

private struct DisplayModeControls: View {
    @EnvironmentObject private var model: AppModel
    let display: DisplaySnapshot
    let catalog: DisplayModeCatalog
    @State private var hiDPIOnly = false

    private var hiDPI: [DisplayModeOption] { catalog.resolutions.filter(\.isHiDPI) }
    private var standard: [DisplayModeOption] { catalog.resolutions.filter { !$0.isHiDPI } }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 265), spacing: 12)], spacing: 12) {
            DisplayControlPanel(title: "화면 크기", symbol: "rectangle.arrowtriangle.2.outward",
                                helpText: "보이는 작업 공간의 크기입니다. HiDPI는 더 많은 픽셀로 글자와 이미지를 그립니다.", minimumHeight: 116) {
                Menu {
                    if !hiDPI.isEmpty {
                        Section("HiDPI") { choices(hiDPI) }
                    }
                    if (!hiDPIOnly || hiDPI.isEmpty) && !standard.isEmpty {
                        Section("일반") { choices(standard) }
                    }
                } label: {
                    SelectionMenuLabel(symbol: "display", value: catalog.current.logical.title)
                }
                .buttonStyle(.plain)
                if hiDPI.isEmpty {
                    Text("macOS에서 제공하는 HiDPI 모드가 없습니다.").font(.caption).foregroundStyle(.secondary)
                } else {
                    Toggle("HiDPI만 보기 (\(hiDPI.count)개)", isOn: $hiDPIOnly)
                        .disabled(standard.isEmpty)
                }
            }
            DisplayControlPanel(title: "주사율", symbol: "gauge.with.dots.needle.50percent",
                                helpText: "같은 화면 크기와 렌더링 해상도를 지원하는 주사율입니다.", minimumHeight: 116) {
                if catalog.rates.count > 1 {
                    Menu {
                        ForEach(catalog.rates) { mode in
                            modeButton(mode, label: mode.rateTitle)
                        }
                    } label: {
                        SelectionMenuLabel(symbol: "waveform", value: catalog.current.rateTitle)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(catalog.current.rateTitle).font(.headline).monospacedDigit().frame(minHeight: 38)
                }
                Text(catalog.rates.count > 1 ? "화면 크기 변경 시 가장 가까운 주사율을 선택합니다." : "현재 화면 크기에서 선택할 수 있는 주사율이 하나입니다.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        if display.isMirrored {
            Label("미러링을 종료한 뒤 화면 모드를 변경하세요.", systemImage: "rectangle.on.rectangle")
                .font(.callout).foregroundStyle(.secondary)
        } else if (display.nativeModel != nil || display.allowsVirtual) && model.displayPreview?.identity.id != display.id {
            NativeHiDPIControls(display: display, catalog: catalog)
        }
    }

    @ViewBuilder private func choices(_ modes: [DisplayModeOption]) -> some View {
        ForEach(modes) { mode in
            modeButton(mode, label: "\(mode.logical.title) · \(mode.rateTitle)")
        }
    }

    private func modeButton(_ mode: DisplayModeOption, label: String) -> some View {
        Button {
            model.previewDisplay(display, mode: mode)
        } label: {
            if mode == catalog.current { Label(label, systemImage: "checkmark") }
            else { Text(label) }
        }
    }
}

struct DisplayView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 16) {
            if let trial = model.displayPreview {
                HStack(spacing: 12) {
                    if case .preparing = trial.phase {
                        ProgressView().controlSize(.small)
                        Text("화면 모드 확인 중…")
                    } else {
                        Label(trial.original.name + " · " + trial.title, systemImage: "rectangle.on.rectangle")
                    }
                    Spacer()
                    Button(trial.source != nil ? "미러링 해제" : "되돌리기") { model.restoreDisplay() }
                }
                .padding(12).background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            }
            if model.displays.isEmpty {
                ContentUnavailableView {
                    Label("연결된 디스플레이 없음", systemImage: "display.trianglebadge.exclamationmark")
                } description: {
                    Text("디스플레이 연결을 확인한 뒤 다시 검색하세요.")
                } actions: {
                    Button("다시 검색") { model.reloadDisplays() }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, minHeight: 260)
            }
            ForEach(model.displays) { display in
                    DashboardCard(title: display.name, symbol: "display", minimumHeight: 0, helpText: "상단에서 현재 출력을 확인하고, 아래 메뉴에서 해상도·주사율을 선택하거나 밝기 슬라이더를 조절합니다.") {
                        if let catalog = display.catalog {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 144), spacing: 14)], spacing: 12) {
                                if let panel = display.panelSize {
                                    MetricValue(title: "패널 해상도", value: panel.title, symbol: "display")
                                }
                                MetricValue(title: "렌더링 해상도", value: catalog.current.pixels.title, symbol: "rectangle.inset.filled")
                                MetricValue(title: "화면 배율", value: catalog.current.isHiDPI ? "HiDPI" : "일반", symbol: "sparkles.rectangle.stack")
                                MetricValue(title: "HDR", value: display.hdrCapable ? "지원" : "미지원", symbol: "sun.max")
                            }
                            Divider()
                            DisplayModeControls(display: display, catalog: catalog)
                                .disabled(model.displayPreview != nil || display.isMirrored || model.changingDisplayProfile)
                        }
                        DisplayControlPanel(title: "밝기", symbol: "sun.max", helpText: "내장 화면, DDC/CI 외부 모니터, 소프트웨어 디밍을 자동으로 선택합니다.") {
                            if let brightness = display.brightness {
                                DisplayBrightnessControl(
                                    displayID: display.displayID,
                                    brightness: brightness,
                                    onCommit: { model.setDisplayBrightness(displayID: display.displayID, percent: $0) }
                                )
                                LabeledContent("제어 방식", value: display.brightnessMethod)
                                    .font(.caption)
                            } else {
                                LabeledContent("상태", value: "DDC/CI 필요")
                                Text("이 모니터는 macOS 표준 밝기 제어를 제공하지 않습니다.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
            }
        }
        .opacity(model.displayFeatureEnabled ? 1 : 0.5)
        .disabled(!model.displayFeatureEnabled)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: model.displayFeatureEnabled)
    }
}

private struct DisplayControlPanel<Content: View>: View {
    let title: String
    let symbol: String
    let helpText: String
    let minimumHeight: CGFloat
    @ViewBuilder let content: Content

    init(title: String, symbol: String, helpText: String, minimumHeight: CGFloat = 0, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.helpText = helpText
        self.minimumHeight = minimumHeight
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: symbol).foregroundStyle(.tint)
                Text(title).font(.subheadline.weight(.semibold))
                InfoTip(helpText)
                Spacer()
            }
            content
        }
        .frame(maxWidth: .infinity, minHeight: minimumHeight, alignment: .topLeading)
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.7), in: RoundedRectangle(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).stroke(Color(nsColor: .separatorColor).opacity(0.65)) }
    }
}

private struct SelectionMenuLabel: View {
    let symbol: String
    let value: String

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).foregroundStyle(.secondary)
            Text(value).lineLimit(1)
            Spacer()
            Text("선택").font(.caption.weight(.medium)).foregroundStyle(.tint)
            Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.tint)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 38)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).stroke(Color(nsColor: .separatorColor).opacity(0.8)) }
        .contentShape(Rectangle())
    }
}

private struct DisplayBrightnessControl: View {
    let displayID: CGDirectDisplayID
    let brightness: Double
    let onCommit: (Double) -> Void
    @State private var draft: Double
    @State private var isEditing = false

    init(displayID: CGDirectDisplayID, brightness: Double, onCommit: @escaping (Double) -> Void) {
        self.displayID = displayID
        self.brightness = brightness
        self.onCommit = onCommit
        _draft = State(initialValue: brightness)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "sun.min")
                Slider(value: $draft, in: 0...100, onEditingChanged: { editing in
                    isEditing = editing
                    if !editing { onCommit(draft) }
                })
                Image(systemName: "sun.max")
                Text("\(Int(draft))%")
                    .monospacedDigit()
                    .frame(width: 42, alignment: .trailing)
            }
            Text(isEditing ? "\(Int(draft))% · 놓으면 적용" : "슬라이더를 놓을 때 모니터에 한 번만 적용됩니다.")
                .font(.caption2)
                .foregroundStyle(isEditing ? Color.accentColor : Color.secondary)
        }
        .onChange(of: brightness) { _, newValue in
            if !isEditing { draft = newValue }
        }
    }
}
