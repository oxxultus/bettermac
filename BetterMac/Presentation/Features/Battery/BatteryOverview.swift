import BetterMacDomain
import SwiftUI

struct BatteryOverview: View {
    @ObservedObject var model: AppModel

    private var powerStatus: String {
        model.batteryPowerStatus
    }

    private var powerDetail: String {
        if powerStatus != "자동 방전 중" && model.batteryLimitObservation.state == .systemGauging {
            return model.autoDischarge ? "macOS 잔량 보정 · 자동 방전 대기" : "macOS 잔량 보정 중"
        }
        switch powerStatus {
        case "자동 방전 중":
            let source = model.batteryHelperDiagnostic.contains("어댑터 차단 확인") ? "어댑터 차단 확인" : "충전 한도 적용 중 · 어댑터 연결"
            return "\(source) · 목표 \(Int(model.chargeLimit))% · \(abs(model.batteryCurrentMilliAmps).formatted())mA 방전"
        case "어댑터 사용":
            if !model.customChargeGuardsAvailable && !model.sailingMode { return "충전 대기 · 재충전은 시스템 제어" }
            let resume = max(20, Int(model.chargeLimit - (model.sailingMode ? model.sailingRange : 5)))
            return "충전 보류 정책 · \(resume)% 이하에서 해제"
        case "충전 중":
            if model.batteryProtection && model.batteryLevel >= Int(model.chargeLimit) {
                return "상한 \(Int(model.chargeLimit))% 도달 · 아직 충전 중"
            }
            return "\(Int(model.chargeLimit))%까지 충전"
        default:
            let current = abs(model.batteryCurrentMilliAmps).formatted()
            return model.batteryState == "전원 어댑터"
                ? "어댑터 연결됨 · \(current)mA 방전"
                : "\(current)mA 방전"
        }
    }

    @ViewBuilder private var metrics: some View {
        BatteryMetric(title: "상태", value: model.batteryHealth.map { $0 >= 80 ? "정상" : "점검 권장" } ?? "—", symbol: "checkmark.seal")
        BatteryMetric(title: "온도", value: model.batteryTemperature.map { String(format: "%.1f°C", $0) } ?? "—", symbol: "thermometer.medium")
        BatteryMetric(title: "건강도", value: model.batteryHealth.map { "\($0)%" } ?? "—", symbol: "heart.text.square")
        BatteryMetric(title: "사이클", value: model.cycleCount.map(String.init) ?? "—", symbol: "arrow.triangle.2.circlepath")
    }

    var body: some View {
        HStack(alignment: .center, spacing: 26) {
            VStack(alignment: .center, spacing: 12) {
                BatteryStatusGauge(
                    level: model.batteryLevel,
                    status: powerStatus,
                    color: model.batteryPowerState.color
                )
                .id(powerStatus)

                VStack(alignment: .leading, spacing: 5) {
                    BatteryStatusLegend(color: BatteryPowerState.charging.color, title: "충전 중", active: model.batteryPowerState == .charging)
                    BatteryStatusLegend(color: BatteryPowerState.adapter.color, title: "어댑터 사용", active: model.batteryPowerState == .adapter)
                    BatteryStatusLegend(color: BatteryPowerState.automatic.color, title: "자동 방전", active: model.batteryPowerState == .automatic)
                    BatteryStatusLegend(color: BatteryPowerState.battery.color, title: "배터리 사용", active: model.batteryPowerState == .battery)
                }
                .frame(width: 98, alignment: .leading)
            }
            .frame(width: 130, alignment: .center)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: powerStatus == "자동 방전 중" || powerStatus == "배터리 사용" ? "battery.50percent" : "powerplug")
                    Text(powerStatus)
                        .fontWeight(.semibold)
                    Text(powerDetail)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .font(.subheadline)
                .foregroundStyle(powerStatus == "자동 방전 중" ? Color.purple : Color.primary)
                .contentTransition(.numericText())
                .accessibilityElement(children: .combine)
                if model.batteryPowerState != .automatic, let message = model.batteryLimitObservation.message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(model.batteryLimitObservation.state == .delayed || model.batteryLimitObservation.state == .aboveLimit
                                         ? Color.orange : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if model.autoDischarge && model.batteryLimitObservation.state == .systemGauging {
                    Text(model.clamshellDischarge
                         ? "완충과 충전 중지가 확인되면 덮개를 닫아도 외장 화면을 보호하면서 상한까지 방전합니다."
                         : "완충과 충전 중지가 확인되면 덮개가 열린 상태에서 상한까지 방전합니다.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if model.batteryLimitObservation.state == .delayed {
                    Button("충전 설정 다시 적용") { model.applyBatteryPolicy() }
                        .disabled(model.batteryFeatureTransitioning || model.batteryHelperUpdateInProgress)
                }
                if powerStatus == "자동 방전 중" {
                    Text(model.batteryHelperDiagnostic.contains("어댑터 차단 확인")
                         ? model.batteryHelperDiagnostic
                         : "설정한 한도보다 높은 상태에서 방전이 관측됩니다. 자동 방전 상태 표시이며, 앱이 어댑터를 차단했다는 뜻은 아닙니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if powerStatus == "배터리 사용", model.batteryState == "전원 어댑터" {
                    Text("어댑터가 연결되어 있지만 배터리 전력이 사용되고 있습니다. 앱의 어댑터 차단은 확인되지 않았으며, 시스템 충전 제어 등 원인은 별도 확인이 필요합니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { metrics }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 12) {
                        metrics
                    }
                }
                if let health = model.batteryHealth {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("최대 용량")
                            Spacer()
                            Text("\(health)%").monospacedDigit()
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.secondary.opacity(0.14))
                                Capsule()
                                    .fill(health >= 80 ? Color.green : Color.orange)
                                    .frame(width: geometry.size.width * (min(1, max(0, Double(health) / 100))))
                            }
                        }
                        .frame(height: 8)
                    }
                }
                BatteryHistoryPlot(samples: model.batteryHistory,
                                   limit: model.batteryProtection ? Int(model.chargeLimit) : nil)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
    }
}

private struct BatteryStatusLegend: View {
    let color: Color
    let title: String
    let active: Bool

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title)
                .font(.caption2.weight(active ? .semibold : .regular))
                .foregroundStyle(active ? .primary : .secondary)
        }
        .accessibilityLabel("\(title)\(active ? ", 현재 상태" : "")")
    }
}

private struct BatteryStatusGauge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let level: Int
    let status: String
    let color: Color

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.16), lineWidth: 11)
            Circle()
                .trim(from: 0, to: min(1, max(0, Double(level) / 100)))
                .stroke(
                    color,
                    style: StrokeStyle(lineWidth: 11, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: level)
            Text("\(level)%")
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .monospacedDigit()
        }
        .frame(width: 90, height: 90)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("배터리 \(level)%, \(status)")
        .help("\(status) · 배터리 \(level)%")
    }
}

private struct BatteryMetric: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).fontWeight(.semibold).monospacedDigit()
            }
        }
        .frame(minWidth: 110, maxWidth: .infinity, alignment: .leading)
    }
}
