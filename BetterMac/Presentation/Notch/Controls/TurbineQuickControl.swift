import SwiftUI

struct TurbineQuickControl: View {
    @ObservedObject var model: AppModel
    let compact: Bool
    @AppStorage("SelectedFanPresetID") private var selectedPresetID = FanPreset.automatic.rawValue
    @AppStorage("SavedFanPresets") private var savedFanPresets = Data()
    @EnvironmentObject private var controller: NotchController

    private var presets: [SavedFanPreset] {
        (try? JSONDecoder().decode([SavedFanPreset].self, from: savedFanPresets)) ?? []
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reveal = false

    var body: some View {
        let currentMode = mode
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                SummaryHeading(feature: .turbine, title: "팬 속도", color: .teal)
                Spacer(minLength: 2)
                Button { controller.setExpanded(!controller.expanded) } label: {
                    HStack(spacing: 5) {
                        if !compact { Image(systemName: "slider.horizontal.3") }
                        Text(currentMode).lineLimit(1).truncationMode(.tail)
                        Image(systemName: controller.expanded ? "chevron.up" : "chevron.down").font(.caption2.weight(.semibold))
                    }
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 9).frame(height: 23)
                    .background(.primary.opacity(0.06), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(!model.fanFeatureRequested || !model.fans.contains(where: \.controllable) || model.fanControlsBusy || model.fanHelperUpdateAvailable)
                .help("터빈 프리셋 선택")
                .accessibilityLabel("터빈 프리셋 선택").accessibilityValue(currentMode)
            }
            if model.fanHelperUpdateAvailable || model.fans.isEmpty || !model.fanHelperResponsive {
                Text(connectionStatus)
                    .font(.callout).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.fans.count > 2 {
                ScrollView {
                    ForEach(model.fans) { fan in reading(fan, small: true) }
                }
            } else if compact {
                VStack(spacing: 9) {
                    ForEach(model.fans) { fan in reading(fan, small: true) }
                }
                .frame(maxHeight: .infinity)
            } else {
                HStack(spacing: 16) {
                    ForEach(model.fans) { fan in
                        if fan.id != model.fans.first?.id { Divider().frame(height: 70) }
                        reading(fan, small: false)
                    }
                }
                .frame(maxHeight: .infinity)
            }
        }
        .summarySurface()
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) { reveal = true } }
        .onDisappear { reveal = false }
    }

    private func reading(_ fan: FanReading, small: Bool) -> some View {
        let ratio = min(1, max(0, Double(fan.currentRPM) / Double(max(1, fan.maximumRPM))))
        return HStack(spacing: small ? 9 : 13) {
            SummarySpinningFan(rpm: fan.currentRPM)
                .foregroundStyle(Color.teal)
                .frame(width: small ? 23 : 40, height: small ? 23 : 40)
                .padding(small ? 6 : 10)
                .background(Color.teal.opacity(0.09), in: Circle())
            VStack(alignment: .leading, spacing: small ? 2 : 5) {
                Text("팬 \(fan.id + 1)").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(fan.currentRPM.formatted())
                        .font(.system(size: small ? 18 : 25, weight: .semibold, design: .rounded))
                    Text("RPM").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                }
                .lineLimit(1).monospacedDigit()
                Capsule().fill(.primary.opacity(0.08)).frame(height: 4)
                    .overlay {
                        Capsule().fill(Color.teal)
                            .scaleEffect(x: reveal || reduceMotion ? ratio : 0, anchor: .leading)
                            .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: ratio)
                    }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .help("팬 \(fan.id + 1) · 최대 \(fan.maximumRPM.formatted()) RPM")
    }

    private var connectionStatus: String {
        if !model.services.environment.hasTeam { return "팀 서명 빌드 필요" }
        if model.fanHelperState != .enabled { return "설정에서 팬 제어를 허용하세요" }
        if model.fanHelperUpdateAvailable { return "팬 제어 업데이트 필요" }
        return model.fanSnapshotFailureCount > 0 || model.fanHelperResponsive ? "팬 센서 응답 대기 중" : "팬 연결 확인 중"
    }

    private var mode: String {
        if model.fanControlsBusy { return "적용 중" }
        if !model.fanFeatureRequested { return "꺼짐" }
        if !model.fans.isEmpty && !model.fans.contains(where: \.controllable) { return "읽기 전용" }
        if model.fanCurveEnabled { return FanPreset.temperature.title }
        if !model.fanManualModes.values.contains(true) { return FanPreset.automatic.title }
        return presets.first(where: { $0.id == selectedPresetID })?.name
            ?? (selectedPresetID != FanPreset.automatic.rawValue ? FanPreset(rawValue: selectedPresetID)?.title : nil)
            ?? "수동"
    }
}

struct TurbinePresets: View {
    @ObservedObject var model: AppModel
    @AppStorage("SelectedFanPresetID") private var selectedPresetID = FanPreset.automatic.rawValue
    @AppStorage("SavedFanPresets") private var savedFanPresets = Data()
    @State private var isApplying = false

    var body: some View {
        let presets = (try? JSONDecoder().decode([SavedFanPreset].self, from: savedFanPresets)) ?? []
        VStack(alignment: .leading, spacing: 10) {
            if isApplying || model.fanControlsBusy { ProgressView("팬 제어 적용 중…").controlSize(.small) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 116))], spacing: 8) {
                presetButton(.automatic, ratio: nil)
                presetButton(.quiet, ratio: 0.25)
                presetButton(.balanced, ratio: 0.55)
                presetButton(.maximum, ratio: 1)
                presetButton(.temperature, ratio: nil)
            }
            if !presets.isEmpty {
                HStack {
                    Text("내 프리셋").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    Spacer()
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 152))], spacing: 8) {
                    ForEach(presets) { preset in
                        pickerButton(preset.name, detail: presetDescription(preset), symbol: "slider.horizontal.3", active: selectedPresetID == preset.id) {
                            applySavedPreset(preset)
                        }
                    }
                }
            }
        }
        .disabled(!model.fanFeatureRequested || !model.fanHelperResponsive || model.fanHelperUpdateAvailable
                  || !model.fans.contains(where: \.controllable) || model.fanControlsBusy)
    }

    @ViewBuilder
    private func presetButton(_ preset: FanPreset, ratio: Double?) -> some View {
        pickerButton(preset.title, detail: nil, symbol: preset.symbol, active: selectedPresetID == preset.rawValue) {
            selectedPresetID = preset.rawValue
            model.fanCurveEnabled = preset == .temperature
            guard preset != .temperature else {
                model.refreshThermals()
                return
            }
            isApplying = true
            model.applyFanPreset(ratio: ratio) { _ in
                isApplying = false
            }
        }
    }

    private func applySavedPreset(_ preset: SavedFanPreset) {
        selectedPresetID = preset.id
        model.fanCurveEnabled = false
        isApplying = true
        model.applyFanTargets(preset.fanTargets) { _ in
            isApplying = false
        }
    }

    private func presetDescription(_ preset: SavedFanPreset) -> String {
        let values = model.fans.compactMap { fan in preset.fanTargets[fan.id].map { "\($0.formatted())" } }
        return values.isEmpty ? "저장된 RPM 없음" : values.joined(separator: " · ") + " RPM"
    }

    private func pickerButton(_ title: String, detail: String?, symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Label(title, systemImage: active ? "checkmark.circle.fill" : symbol)
                    .font(.caption.weight(.semibold))
                if let detail {
                    Text(detail).font(.caption2).lineLimit(1).minimumScaleFactor(0.75)
                }
            }
            .foregroundStyle(active ? Color.accentColor.ink : Color.primary)
            .frame(maxWidth: .infinity, minHeight: detail == nil ? 38 : 48)
            .background(active ? Color.accentColor : Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
            .overlay { RoundedRectangle(cornerRadius: 7).stroke(Color(nsColor: .separatorColor).opacity(active ? 0 : 0.7)) }
        }
        .buttonStyle(.plain)
        .disabled(isApplying)
    }
}
