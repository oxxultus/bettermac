import SwiftUI

struct NotchDisclosure: View {
    let feature: Feature
    @ObservedObject var conversion: FileConversion
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var controller: NotchController
    @State private var hoverTask: Task<Void, Never>?
    @State private var historyCount = 10

    private var title: String {
        switch feature {
        case .battery: "충전 상한 프리셋"
        case .turbine: "터빈 프리셋"
        case .caffeine: "타이머 설정"
        case .display: "밝기와 디스플레이"
        case .network: "측정 기록"
        case .conversion: conversion.stage == .ready ? "변환 옵션" : "저장 옵션"
        default: feature.title
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            Button {
                hoverTask?.cancel()
                controller.setExpanded(!controller.expanded)
            } label: {
                HStack(spacing: 6) {
                    Text(title).font(.callout.weight(.medium))
                    Image(systemName: "chevron.down").font(.caption.bold())
                        .rotationEffect(.degrees(controller.expanded ? 180 : 0))
                }
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity).frame(height: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(title + (controller.expanded ? " 접기" : " 펼치기"))
            .onHover { inside in
                hoverTask?.cancel()
                guard inside, !controller.expanded else { return }
                hoverTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(260))
                    guard !Task.isCancelled, controller.selected == feature else { return }
                    controller.setExpanded(true)
                }
            }
            .onDisappear { hoverTask?.cancel() }

            if controller.expanded {
                ScrollView {
                    details
                        .frame(maxWidth: .infinity, alignment: .leading).padding(14)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: {
                            controller.fitDetails($0, for: feature)
                        }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: controller.detailHeight)
                .background(.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 16))
                .transition(.identity)
            }
        }
    }

    @ViewBuilder private var details: some View {
        switch feature {
        case .battery:
            if model.chargeEnforcementAvailable && model.batteryProtection {
                let limits = model.allowChargeLimitsBelow80 ? [50, 60, 65, 70, 75, 80, 90, 100] : [80, 85, 90, 95, 100]
                choices(limits, current: Int(model.chargeLimit)) { model.chargeLimit = Double($0) }
                    .disabled(model.batteryFeatureTransitioning || model.batteryHelperUpdateInProgress ||
                              model.batteryPolicyNeedsUpdate || model.calibrationMode)
            } else {
                Text("볼트에서 충전 보호와 제어 권한을 확인하세요.").foregroundStyle(.secondary)
            }
        case .turbine: TurbinePresets(model: model)
        case .caffeine: CaffeineView(inline: true)
        case .display:
            VStack(alignment: .leading, spacing: 10) {
                if model.displays.count > 1 {
                    ForEach(model.displays) { display in
                        Button { model.selectDisplay(display.displayID) } label: {
                            Label(display.name, systemImage: display.displayID == model.displayID ? "checkmark.circle.fill" : "display")
                        }.buttonStyle(.plain)
                    }
                }
                choices([10, 25, 50, 75, 100], current: Int(model.brightness.rounded())) {
                    model.setDisplayBrightness(displayID: model.displayID, percent: Double($0))
                }.disabled(model.displayID == 0)
            }
        case .network:
            if model.speedTestHistory.isEmpty {
                Text("속도 측정을 마치면 여기에 기록이 표시됩니다.").foregroundStyle(.secondary)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("최근 측정").font(.headline)
                        Spacer()
                        Picker("표시할 기록", selection: $historyCount) {
                            ForEach([5, 10, 30], id: \.self) { Text("\($0)건").tag($0) }
                        }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                    SpeedHistoryChart(samples: Array(model.speedTestHistory.suffix(historyCount)))
                }
            }
        case .conversion:
            VStack(alignment: .leading, spacing: 10) {
                if conversion.stage == .ready {
                    ConversionOptions(conversion: conversion, compact: true)
                    Divider()
                }
                Text(conversion.folder.path(percentEncoded: false)).font(.callout).lineLimit(2).truncationMode(.middle)
                HStack {
                    Button("저장 폴더 선택") { conversion.choose(directory: true) }
                    Button("파일 선택") { conversion.choose() }
                    Spacer()
                    Text("원본 유지").font(.caption).foregroundStyle(.secondary)
                }
            }.disabled(conversion.isPicking || conversion.stage == .running)
        default: EmptyView()
        }
    }

    private func choices(_ values: [Int], current: Int, apply: @escaping (Int) -> Void) -> some View {
        let usable = max(1, Int((controller.grid.width - 62) / 72))
        let rows = (values.count + usable - 1) / usable
        let columns = (values.count + rows - 1) / rows
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: columns), spacing: 8) {
            ForEach(values, id: \.self) { value in
                Button {
                    if current != value { apply(value) }
                } label: {
                    Text("\(value)%").font(.callout.weight(.semibold))
                        .frame(maxWidth: .infinity).frame(height: 34)
                        .background(current == value ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.06),
                                    in: RoundedRectangle(cornerRadius: 9))
                        .overlay { if current == value { RoundedRectangle(cornerRadius: 9).stroke(Color.accentColor) } }
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(current == value ? .isSelected : [])
            }
        }
    }
}
