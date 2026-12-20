import SwiftUI

struct FanSpeedOverviewCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let fans: [FanReading]

    var body: some View {
        DashboardCard(title: "팬 모니터", symbol: "gauge.with.dots.needle.67percent", minimumHeight: 0, helpText: "각 팬의 현재 회전 속도를 하드웨어 최소·최대 RPM 범위에 비례해 표시합니다.") {
            if fans.isEmpty {
                ContentUnavailableView("팬 정보를 기다리는 중", systemImage: "fan", description: Text("Fan Helper에서 회전 속도를 불러오고 있습니다."))
                    .frame(maxWidth: .infinity, minHeight: 90)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: min(max(fans.count, 1), 3)), spacing: 12) {
                    ForEach(fans) { fan in
                        let span = max(fan.maximumRPM - fan.minimumRPM, 1)
                        let progress = min(max(Double(fan.currentRPM - fan.minimumRPM) / Double(span), 0), 1)
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 10) {
                                Image(systemName: "fan.fill")
                                    .font(.title2)
                                    .foregroundStyle(Color.accentColor)
                                    .rotationEffect(.degrees(Double(fan.currentRPM % 360)))
                                    .animation(reduceMotion ? nil : .linear(duration: 0.6), value: fan.currentRPM)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(fan.name).font(.subheadline.weight(.semibold))
                                    Text("\(fan.currentRPM.formatted()) RPM")
                                        .font(.title3.weight(.bold)).monospacedDigit()
                                }
                                Spacer()
                                Text("\(Int(progress * 100))%")
                                    .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                            }
                            GeometryReader { geometry in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.secondary.opacity(0.14))
                                    Capsule().fill(Color.accentColor.gradient)
                                        .frame(width: geometry.size.width * progress)
                                }
                            }
                            .frame(height: 8)
                            .animation(reduceMotion ? nil : .smooth(duration: 0.55), value: progress)
                            HStack {
                                Text("최소 \(fan.minimumRPM.formatted())")
                                Spacer()
                                Text("최대 \(fan.maximumRPM.formatted())")
                            }
                            .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .padding(14)
                        .background(Color.secondary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.07)) }
                    }
                }
            }
        }
    }
}

private struct TemperatureSensorRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let sensor: ThermalSensorReading
    let category: SensorCategory
    private var progress: Double { min(max((sensor.value - 30) / 70, 0), 1) }
    private var color: Color { sensor.value >= 85 ? .red : sensor.value >= 70 ? .orange : .green }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Image(systemName: category.symbol)
                    .foregroundStyle(category.color)
                    .frame(width: 18)
                Text(category.displayName(for: sensor))
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Spacer()
                HStack(spacing: 2) {
                    Text(sensor.value, format: .number.precision(.fractionLength(1))).monospacedDigit()
                    Text("°C").foregroundStyle(.secondary)
                }
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.13))
                    Capsule().fill(color).frame(width: geometry.size.width * progress)
                }
            }
            .frame(height: 7)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: progress)
        }
        .padding(12)
        .background(category.color.opacity(0.055), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.07), lineWidth: 1)
        }
    }
}

struct SensorGroup: View {
    let category: SensorCategory
    let sensors: [ThermalSensorReading]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: category.symbol).foregroundStyle(category.color)
                Text(category.title).font(.headline)
                Text("\(sensors.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(sensors) { sensor in
                    TemperatureSensorRow(sensor: sensor, category: category)
                }
            }
        }
    }
}

enum SensorCategory: Int, CaseIterable, Identifiable {
    case cpu, gpu, soc, ssd, battery, power, ambient, system

    var id: Int { rawValue }
    var title: String { switch self {
    case .cpu: "CPU"; case .gpu: "GPU"; case .soc: "SoC"; case .ssd: "SSD"
    case .battery: "배터리"; case .power: "전원"; case .ambient: "주변"; case .system: "시스템"
    } }
    var symbol: String { switch self {
    case .cpu, .soc: "cpu"; case .gpu: "square.stack.3d.up"; case .ssd: "internaldrive"
    case .battery: "battery.75percent"; case .power: "bolt.fill"; case .ambient: "wind"; case .system: "thermometer.medium"
    } }
    var color: Color { switch self {
    case .cpu: .blue; case .gpu: .purple; case .soc: .indigo; case .ssd: .cyan
    case .battery: .green; case .power: .orange; case .ambient: .mint; case .system: .secondary
    } }

    static func sensorCategory(for sensor: ThermalSensorReading) -> Self {
        let value = "\(sensor.name) \(sensor.id)".lowercased()
        if value.contains("gpu") { return .gpu }
        if value.contains("cpu") || value.contains("performance") || value.contains("efficiency") { return .cpu }
        if value.contains("soc") || value.contains("tdie") || value.contains("acc") { return .soc }
        if value.contains("ssd") || value.contains("nand") || value.contains("storage") { return .ssd }
        if value.contains("battery") || value.contains("배터리") { return .battery }
        if value.contains("power") || value.contains("pmu") || value.contains("supply") { return .power }
        if value.contains("ambient") || value.contains("주변") { return .ambient }
        return .system
    }

    func displayName(for sensor: ThermalSensorReading) -> String {
        let parts = sensor.name.split(separator: "·", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        return parts.count == 2 ? parts[1] : sensor.name
    }
}

struct FanControlCard: View {
    @ObservedObject var model: AppModel
    let fan: FanReading
    @State private var rpmText: String
    @FocusState private var rpmFieldFocused: Bool

    init(model: AppModel, fan: FanReading) {
        self.model = model
        self.fan = fan
        _rpmText = State(initialValue: String(Int(model.fanTargets[fan.id] ?? Double(fan.currentRPM))))
    }

    private var manual: Binding<Bool> {
        Binding(
            get: { model.fanManualModes[fan.id] ?? false },
            set: { value in
                guard !model.fanControlsBusy else { return }
                if value { model.setFanTarget(fan, rpm: model.fanTargets[fan.id] ?? Double(fan.currentRPM)) }
                else { model.setFanAutomatic(fan) }
            }
        )
    }

    var body: some View {
        DashboardCard(title: fan.name, symbol: "fan", minimumHeight: 0, helpText: "자동은 macOS가 팬을 제어합니다. 고정 모드에서는 슬라이더를 놓을 때 RPM을 적용하며 하드웨어 최소·최대 범위로 제한됩니다.") {
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("현재").font(.caption).foregroundStyle(.secondary)
                    Text("\(fan.currentRPM) RPM").font(.title2.weight(.semibold)).monospacedDigit()
                }
                Spacer()
                if fan.controllable {
                    Picker("제어 방식", selection: manual) {
                        Text("자동").tag(false)
                        Text("고정").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                } else {
                    Text("모니터링 전용")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            if fan.controllable {
                HStack(spacing: 10) {
                    Text("\(fan.minimumRPM)").font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                    Slider(value: Binding(
                        get: { model.fanTargets[fan.id] ?? Double(fan.currentRPM) },
                        set: {
                            model.fanTargets[fan.id] = $0
                            if !rpmFieldFocused { rpmText = String(Int($0)) }
                        }
                    ), in: Double(fan.minimumRPM)...Double(fan.maximumRPM), step: 50, onEditingChanged: { editing in
                        if !editing, manual.wrappedValue { model.setFanTarget(fan, rpm: model.fanTargets[fan.id] ?? Double(fan.currentRPM)) }
                    })
                    .disabled(!manual.wrappedValue || model.fanCurveEnabled)
                    Text("\(fan.maximumRPM)").font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                    TextField("RPM", text: $rpmText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 78)
                    .focused($rpmFieldFocused)
                    .onSubmit { applyRPMText() }
                    .onChange(of: rpmFieldFocused) { _, focused in if !focused { applyRPMText() } }
                    .disabled(!manual.wrappedValue || model.fanCurveEnabled)
                }
                let target = Int(model.fanTargets[fan.id] ?? Double(fan.currentRPM))
                let isTransitioning = abs(fan.currentRPM - target) > 100
                Text(model.fanCurveEnabled ? "온도 연동이 현재 RPM을 자동 계산합니다." : manual.wrappedValue ? "목표 \(target) RPM\(isTransitioning ? " · 회전 속도 전환 중" : " · 적용됨")" : "macOS 자동 제어")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            } else {
                Text("이 모델은 팬 제어용 SMC 키를 공개하지 않아 속도만 표시합니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .disabled(model.fanControlsBusy || model.fanHelperUpdateAvailable)
    }

    private func applyRPMText() {
        guard !model.fanControlsBusy else { return }
        guard let entered = Int(rpmText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            rpmText = String(Int(model.fanTargets[fan.id] ?? Double(fan.currentRPM)))
            return
        }
        let rpm = min(max(entered, fan.minimumRPM), fan.maximumRPM)
        rpmText = String(rpm)
        model.fanTargets[fan.id] = Double(rpm)
        if manual.wrappedValue { model.setFanTarget(fan, rpm: Double(rpm)) }
    }
}

struct TemperatureRangeControl: View {
    @Binding var low: Double
    @Binding var high: Double
    @State private var draggingLow: Bool?
    private let bounds = 30.0...100.0

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Label("최소 회전", systemImage: "fan").foregroundStyle(.secondary)
                Text("\(Int(low))°C").monospacedDigit().fontWeight(.semibold)
                Spacer()
                Label("최대 회전", systemImage: "fan.fill").foregroundStyle(.secondary)
                Text("\(Int(high))°C").monospacedDigit().fontWeight(.semibold)
            }
            GeometryReader { geometry in
                let width = max(geometry.size.width - 20, 1)
                let lowX = 10 + width * (low - bounds.lowerBound) / (bounds.upperBound - bounds.lowerBound)
                let highX = 10 + width * (high - bounds.lowerBound) / (bounds.upperBound - bounds.lowerBound)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.16)).frame(height: 8).padding(.horizontal, 10)
                    Capsule().fill(Color.accentColor.opacity(0.75))
                        .frame(width: max(highX - lowX, 0), height: 8)
                        .offset(x: lowX)
                    rangeHandle(x: lowX)
                    rangeHandle(x: highX)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let normalized = min(max((value.location.x - 10) / width, 0), 1)
                            let temperature = (bounds.lowerBound + normalized * (bounds.upperBound - bounds.lowerBound)).rounded()
                            if draggingLow == nil { draggingLow = abs(temperature - low) <= abs(temperature - high) }
                            if draggingLow == true { low = min(temperature, high - 5) }
                            else { high = max(temperature, low + 5) }
                        }
                        .onEnded { _ in draggingLow = nil }
                )
            }
            .frame(height: 28)
            HStack {
                Text("30°C"); Spacer(); Text("온도에 따라 RPM 자동 보간"); Spacer(); Text("100°C")
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.top, 4)
    }

    private func rangeHandle(x: Double) -> some View {
        Circle()
            .fill(.background)
            .overlay(Circle().stroke(Color.accentColor, lineWidth: 3))
            .shadow(color: .black.opacity(0.14), radius: 3, y: 1)
            .frame(width: 20, height: 20)
            .offset(x: x - 10)
    }
}
