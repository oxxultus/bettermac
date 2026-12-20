import SwiftUI

struct TurbineView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("SelectedFanPresetID") private var fanPresetID = FanPreset.automatic.rawValue
    @AppStorage("SavedFanPresets") private var savedFanPresets = Data()
    @State private var isApplyingPreset = false
    @State private var showsPresetEditor = false
    @State private var presetName = ""
    @State private var presetPercent = 50.0

    private var controllableFans: [FanReading] { model.fans.filter(\.controllable) }
    private var customPresets: [SavedFanPreset] { (try? JSONDecoder().decode([SavedFanPreset].self, from: savedFanPresets)) ?? [] }

    var body: some View {
        VStack(spacing: 16) {
            if model.fanHelperState == .enabled, !model.fanHelperUpdateAvailable {
                FanSpeedOverviewCard(fans: model.fans)
                DashboardCard(title: "팬 속도", symbol: "fan", minimumHeight: 0, helpText: "자동은 macOS 제어를 사용합니다. 저소음·균형·최대는 하드웨어 최소·최대 RPM 범위 안에서 즉시 적용되며, 사용자 설정은 팬별로 조절합니다.") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(FanPreset.allCases) { preset in
                            Button {
                                if preset == .temperature {
                                    fanPresetID = preset.rawValue
                                    model.fanCurveEnabled = true
                                    model.refreshThermals()
                                } else if preset == .custom {
                                    model.fanCurveEnabled = false
                                    fanPresetID = preset.rawValue
                                } else {
                                    model.fanCurveEnabled = false
                                    isApplyingPreset = true
                                    apply(preset) { success in
                                        fanPresetID = success ? preset.rawValue : "unconfirmed"
                                        isApplyingPreset = false
                                    }
                                }
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: preset.symbol).font(.title3)
                                    Text(preset.title).font(.caption.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity, minHeight: 58)
                                .contentShape(Rectangle())
                                .background(fanPresetID == preset.rawValue ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(fanPresetID == preset.rawValue ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.06)) }
                            }
                            .buttonStyle(.plain)
                            .disabled(controllableFans.isEmpty || model.fanControlsBusy || model.fanHelperUpdateAvailable)
                        }
                    }
                    if controllableFans.isEmpty {
                        Label(model.fanDiagnostic ?? "팬 제어용 SMC 키를 읽지 못했습니다.", systemImage: "fan.slash")
                            .font(.callout).foregroundStyle(.secondary).padding(.top, 4)
                    } else if fanPresetID == FanPreset.custom.rawValue {
                        ForEach(controllableFans) { fan in FanControlCard(model: model, fan: fan) }
                        Button { preparePresetEditor() } label: {
                            Label("현재 팬 값으로 프리셋 추가", systemImage: "plus")
                                .frame(maxWidth: .infinity, minHeight: 34)
                        }
                        .buttonStyle(.borderedProminent)
                    } else if fanPresetID == FanPreset.temperature.rawValue {
                        TemperatureRangeControl(low: $model.fanCurveLow, high: $model.fanCurveHigh)
                    }
                    if !controllableFans.isEmpty && !customPresets.isEmpty {
                        HStack {
                            Text("내 프리셋").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Spacer()
                            Button { removeSelectedPreset() } label: { Image(systemName: "minus") }
                                .disabled(!fanPresetID.hasPrefix("saved:"))
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            ForEach(customPresets) { preset in
                                Button {
                                    model.fanCurveEnabled = false
                                    isApplyingPreset = true
                                    model.applyFanTargets(preset.fanTargets) { success in
                                        fanPresetID = success ? preset.id : "unconfirmed"
                                        isApplyingPreset = false
                                    }
                                } label: {
                                    VStack(spacing: 5) {
                                        Image(systemName: "slider.horizontal.3")
                                            .font(.title3)
                                        Text(preset.name).font(.caption.weight(.semibold))
                                        Text(presetRPMDescription(preset))
                                            .font(.caption2).foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.75)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 64)
                                    .contentShape(Rectangle())
                                    .background(fanPresetID == preset.id ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(fanPresetID == preset.id ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.06)) }
                                }
                                .buttonStyle(.plain)
                                .disabled(model.fanControlsBusy || model.fanHelperUpdateAvailable)
                            }
                        }
                    }
                    if isApplyingPreset {
                        ProgressView("팬 제어 적용 중…")
                            .controlSize(.small)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else if fanPresetID == "unconfirmed" {
                        Label("팬 설정 적용을 확인하지 못했습니다. 알림의 오류 내용을 확인하세요.", systemImage: "exclamationmark.triangle")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }

                DashboardCard(title: "온도 센서", symbol: "thermometer.medium", minimumHeight: 0, helpText: "Apple Silicon에서는 IOHID, 팬과 보조 값은 AppleSMC에서 5초마다 읽습니다. 센서는 분류와 이름순으로 고정되어 값이 갱신돼도 위치가 바뀌지 않습니다.") {
                    if model.thermalSensors.isEmpty {
                        ContentUnavailableView("읽을 수 있는 센서 없음", systemImage: "thermometer.medium", description: Text("이 Mac에서 접근 가능한 IOHID 또는 SMC 온도 센서를 찾지 못했습니다."))
                            .frame(maxWidth: .infinity, minHeight: 120)
                    } else {
                        VStack(spacing: 18) {
                            ForEach(SensorCategory.allCases) { category in
                                let sensors = model.thermalSensors.filter { SensorCategory.sensorCategory(for: $0) == category }
                                if !sensors.isEmpty { SensorGroup(category: category, sensors: sensors) }
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showsPresetEditor) {
            VStack(spacing: 18) {
                Text("팬 프리셋 추가").font(.title2.weight(.semibold))
                TextField("프리셋 이름", text: $presetName).textFieldStyle(.roundedBorder)
                VStack(spacing: 10) {
                        ForEach(controllableFans) { fan in
                            HStack {
                                Text(fan.name).frame(width: 70, alignment: .leading)
                                Slider(value: Binding(
                                    get: { model.fanTargets[fan.id] ?? Double(fan.currentRPM) },
                                    set: { model.fanTargets[fan.id] = $0 }
                                ), in: Double(fan.minimumRPM)...Double(fan.maximumRPM), step: 50)
                                TextField("RPM", value: Binding(
                                    get: { Int(model.fanTargets[fan.id] ?? Double(fan.currentRPM)) },
                                    set: { model.fanTargets[fan.id] = Double(min(max($0, fan.minimumRPM), fan.maximumRPM)) }
                                ), format: .number)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 76)
                            }
                        }
                }
                HStack {
                    Button("취소") { showsPresetEditor = false }
                    Spacer()
                    Button("추가") { addPreset() }
                        .buttonStyle(.borderedProminent)
                        .disabled(presetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(24)
            .frame(width: 380)
        }
    }

    private func addPreset() {
        var presets = customPresets
        let preset = SavedFanPreset(
            name: presetName.trimmingCharacters(in: .whitespacesAndNewlines),
            kind: .fixed,
            ratio: presetPercent / 100,
            fanTargets: Dictionary(uniqueKeysWithValues: controllableFans.map { ($0.id, Int(model.fanTargets[$0.id] ?? Double($0.currentRPM))) }),
            lowTemperature: model.fanCurveLow,
            highTemperature: model.fanCurveHigh
        )
        presets.append(preset)
        savedFanPresets = (try? JSONEncoder().encode(presets)) ?? Data()
        presetName = ""
        presetPercent = 50
        fanPresetID = preset.id
        showsPresetEditor = false
    }

    private func preparePresetEditor() {
        for fan in controllableFans where model.fanTargets[fan.id] == nil {
            model.fanTargets[fan.id] = Double(fan.currentRPM)
        }
        showsPresetEditor = true
    }

    private func removeSelectedPreset() {
        let presets = customPresets.filter { $0.id != fanPresetID }
        savedFanPresets = (try? JSONEncoder().encode(presets)) ?? Data()
        fanPresetID = FanPreset.automatic.rawValue
    }

    private func presetRPMDescription(_ preset: SavedFanPreset) -> String {
        let values = controllableFans.compactMap { fan -> String? in
            guard let rpm = preset.fanTargets[fan.id] else { return nil }
            return "\(fan.name) \(rpm.formatted())"
        }
        return values.isEmpty ? "저장된 RPM 없음" : values.joined(separator: " · ") + " RPM"
    }

    private func apply(_ preset: FanPreset, completion: @escaping (Bool) -> Void) {
        switch preset {
        case .automatic: model.applyFanPreset(ratio: nil, completion: completion)
        case .quiet: model.applyFanPreset(ratio: 0.25, completion: completion)
        case .balanced: model.applyFanPreset(ratio: 0.55, completion: completion)
        case .maximum: model.applyFanPreset(ratio: 1, completion: completion)
        case .temperature: completion(true)
        case .custom: completion(true)
        }
    }
}

struct SavedFanPreset: Codable, Identifiable {
    enum Kind: String, Codable { case fixed, temperature }
    let uuid: UUID
    var name: String
    var kind: Kind
    var ratio: Double
    var fanTargets: [Int: Int]
    var lowTemperature: Double
    var highTemperature: Double
    var id: String { "saved:\(uuid.uuidString)" }

    init(name: String, kind: Kind, ratio: Double, fanTargets: [Int: Int], lowTemperature: Double, highTemperature: Double) {
        uuid = UUID()
        self.name = name
        self.kind = kind
        self.ratio = min(max(ratio, 0), 1)
        self.fanTargets = fanTargets
        self.lowTemperature = lowTemperature
        self.highTemperature = highTemperature
    }
}

enum FanPreset: String, CaseIterable, Identifiable {
    case automatic, quiet, balanced, maximum, temperature, custom
    var id: String { rawValue }
    var title: String { switch self {
    case .automatic: "자동"; case .quiet: "저소음"; case .balanced: "균형"; case .maximum: "최대"; case .temperature: "온도 연동"; case .custom: "사용자 설정"
    } }
    var symbol: String { switch self {
    case .automatic: "a.circle"; case .quiet: "speaker.slash"; case .balanced: "gauge.with.dots.needle.50percent"; case .maximum: "fan.fill"; case .temperature: "thermometer.medium"; case .custom: "slider.horizontal.3"
    } }
}
