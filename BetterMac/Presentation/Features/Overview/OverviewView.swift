import SwiftUI

struct OverviewView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        let features = Feature.configurable.filter(model.isFeatureEnabled)
        let rows = features.filter { $0 != .battery }
        VStack(alignment: .leading, spacing: 16) {
            if features.contains(.battery) {
                OverviewLink(feature: .battery) {
                    HStack(spacing: 20) {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("볼트 · 배터리", systemImage: "battery.75percent")
                                .font(.headline)
                            Text(model.batteryState == "알 수 없음" ? "—" : "\(model.batteryLevel)%")
                                .font(.system(size: 36, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                            HStack(spacing: 8) {
                                Text(model.batteryFeatureTransitioning ? "설정 변경 중" :
                                     model.batteryPowerState != .automatic && model.batteryLimitObservation.state == .systemGauging ? "잔량 보정 중" : model.batteryPowerStatus)
                                    .help(model.batteryPowerHelp)
                                if let temperature = model.batteryTemperature {
                                    Text("\(temperature, format: .number.precision(.fractionLength(1)))°C")
                                }
                            }
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                        }
                        .fixedSize()
                        BatteryHistoryPlot(samples: model.batteryHistory,
                                           limit: model.batteryProtection && model.chargeEnforcementAvailable ? Int(model.chargeLimit) : nil)
                    }
                }
                .background(Color.accentColor.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            }

            if !rows.isEmpty {
                VStack(spacing: 0) {
                    ForEach(rows) { feature in
                        if feature != rows.first { Divider().padding(.leading, 62) }
                        let status = status(for: feature)
                        OverviewLink(feature: feature) {
                            HStack(spacing: 12) {
                                Image(systemName: feature.symbol)
                                    .font(.system(size: 16, weight: .medium))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 32, height: 32)
                                    .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(feature.title).font(.headline)
                                    Text(status.detail).font(.subheadline).foregroundStyle(.secondary)
                                        .lineLimit(1).truncationMode(.middle).help(status.detail)
                                }
                                Spacer(minLength: 0)
                                Text(status.value)
                                    .monospacedDigit().fontWeight(.medium)
                                    .multilineTextAlignment(.trailing)
                                    .layoutPriority(1)
                            }
                        }
                    }
                }
                .background(Color(nsColor: .textBackgroundColor).opacity(0.75), in: RoundedRectangle(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.separator, lineWidth: 0.5) }
            }

            if features.isEmpty {
                ContentUnavailableView {
                    Label("켜진 기능이 없습니다", systemImage: "switch.2")
                } description: {
                    Text("설정에서 기능을 켜면 저장된 메뉴 카드 배치도 복원됩니다.")
                } actions: {
                    Button("기능 관리 열기") { model.selectFeature(.appSettings) }
                }
            }
        }
    }

    private func status(for feature: Feature) -> (detail: String, value: String) {
        switch feature {
        case .caffeine:
            return ("잠자기 방지", model.preventSleepStatus)
        case .turbine:
            if model.fanFeatureTransitioning { return ("팬 제어", "설정 변경 중") }
            if model.fanHelperState != .enabled { return ("팬 제어", model.fanHelperState == .requiresApproval ? "승인 필요" : "연결 확인") }
            if model.fanHelperUpdateAvailable { return ("팬 제어", "업데이트 필요") }
            if model.fanSnapshotFailureCount > 0 { return ("팬 센서", "응답 대기 중") }
            guard let rpm = model.fans.map(\.currentRPM).max() else { return ("팬 속도", "확인 중") }
            return (model.fans.count > 1 ? "팬 \(model.fans.count)개 중 최고 속도" : "팬 속도", "\(rpm.formatted()) RPM")
        case .display:
            guard let display = model.displays.first(where: { $0.displayID == model.displayID }) else {
                return ("디스플레이", "연결 없음")
            }
            let rate = display.refreshRate > 0 ? " · \(display.refreshRate) Hz" : ""
            return (display.name, display.resolution + rate)
        case .network:
            let link = model.ethernetConnected ? model.ethernetName : (model.wifiRate > 0 ? model.networkName : "실시간 트래픽")
            guard let down = model.liveDownloadMbps, let up = model.liveUploadMbps else { return (link, "수집 중") }
            return (link, String(format: "↓ %.1f   ↑ %.1f Mbps", down, up))
        case .conversion: return ("이 Mac에서 사진 변환", "JPEG · PNG · WebP")
        case .battery, .overview, .appearance, .appSettings:
            return ("", "")
        }
    }
}

private struct OverviewLink<Content: View>: View {
    @EnvironmentObject private var model: AppModel
    @State private var hovering = false
    let feature: Feature
    @ViewBuilder let content: Content

    var body: some View {
        Button { model.selectFeature(feature) } label: {
            HStack(spacing: 12) {
                content
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(hovering ? Color.accentColor : .secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, feature == .battery ? 18 : 11)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.accentColor.opacity(hovering ? 0.09 : 0), in: RoundedRectangle(cornerRadius: 12))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityHint("\(feature.title) 열기")
    }
}

struct BatteryHistoryPlot: View {
    let samples: [BatterySample]
    let limit: Int?

    var body: some View {
        VStack(spacing: 6) {
            HStack {
                Text("최근 잔량")
                Spacer(minLength: 4)
                if let limit {
                    Path { line in
                        line.move(to: CGPoint(x: 0, y: 1))
                        line.addLine(to: CGPoint(x: 16, y: 1))
                    }
                    .stroke(style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
                    .frame(width: 16, height: 2)
                    Text("설정 상한 \(limit)%")
                }
            }
            if let first = samples.first, let last = samples.last {
                Canvas { context, size in
                    let duration = last.date.timeIntervalSince(first.date)
                    let rect = CGRect(origin: .zero, size: size).insetBy(dx: 4, dy: 4)
                    func y(_ level: Int) -> CGFloat {
                        rect.maxY - rect.height * CGFloat(min(100, max(0, level))) / 100
                    }
                    var line = Path()
                    for sample in samples {
                        let fraction = duration > 0 ? sample.date.timeIntervalSince(first.date) / duration : 1
                        let point = CGPoint(x: rect.minX + rect.width * fraction, y: y(sample.level))
                        if line.isEmpty { line.move(to: point) } else { line.addLine(to: point) }
                    }
                    if duration > 0 {
                        var area = line
                        area.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
                        area.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
                        area.closeSubpath()
                        context.fill(area, with: .linearGradient(Gradient(colors: [.accentColor.opacity(0.22), .clear]),
                            startPoint: CGPoint(x: 0, y: rect.minY), endPoint: CGPoint(x: 0, y: rect.maxY)))
                        context.stroke(line, with: .color(.accentColor), lineWidth: 2)
                    }
                    if let limit {
                        var rule = Path()
                        rule.move(to: CGPoint(x: rect.minX, y: y(limit)))
                        rule.addLine(to: CGPoint(x: rect.maxX, y: y(limit)))
                        context.stroke(rule, with: .color(.secondary), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    }
                    let marker = CGRect(x: rect.maxX - 3.5, y: y(last.level) - 3.5, width: 7, height: 7)
                    context.fill(Path(ellipseIn: marker), with: .color(.accentColor))
                }
                .frame(height: 48)
                HStack {
                    if samples.count > 1 {
                        Text(first.date, style: .time)
                    } else {
                        Text("기록 수집 중")
                    }
                    Spacer()
                    Text(last.date, style: .time)
                }
            } else {
                Text("기록 없음").frame(maxWidth: .infinity, minHeight: 64)
            }
        }
        .font(.caption)
        .monospacedDigit()
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
        .accessibilityValue((samples.last.map { "최근 잔량 \($0.level)%" } ?? "기록 없음") + (limit.map { ", 설정 상한 \($0)%" } ?? ""))
    }
}
