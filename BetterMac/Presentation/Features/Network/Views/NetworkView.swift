import SwiftUI
import Charts

struct NetworkView: View {
    @EnvironmentObject private var model: AppModel
    @State private var confirmClearHistory = false

    var body: some View {
        VStack(spacing: 16) {
            DashboardCard(
                title: "인터넷 속도",
                symbol: "speedometer",
                minimumHeight: 0,
                helpText: "오른쪽 ‘측정’을 눌러 지연 시간·다운로드·업로드를 순서대로 측정합니다. 진행 중에는 같은 버튼으로 취소할 수 있습니다.",
                actionTitle: model.isTestingSpeed ? "취소" : "측정",
                actionSymbol: model.isTestingSpeed ? "xmark" : "play.fill",
                actionDisabled: !model.isTestingSpeed && !model.wifiEnabled && !model.ethernetConnected,
                action: { model.isTestingSpeed ? model.cancelSpeedTest() : model.runSpeedTest() }
            ) {
                HStack(spacing: 16) {
                    MetricValue(title: "다운로드", value: model.speedTestMbps.map { String(format: "%.1f Mbps", $0) } ?? "—", symbol: "arrow.down.circle")
                    MetricValue(title: "업로드", value: model.speedTestUploadMbps.map { String(format: "%.1f Mbps", $0) } ?? "—", symbol: "arrow.up.circle")
                    MetricValue(title: "지연 시간", value: model.speedTestLatencyMs.map { String(format: "%.0f ms", $0) } ?? "—", symbol: "timer")
                }
                if model.isTestingSpeed {
                    ProgressView(value: model.speedTestProgress).tint(.accentColor)
                }
                HStack {
                    Text(model.isTestingSpeed ? "\(model.speedTestPhase) 측정 중…" : (model.speedTestResult ?? "측정 준비"))
                    Spacer()
                    Text("Cloudflare에 접속 IP가 전달됩니다 · 측정당 약 45 MB")
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            if !model.speedTestHistory.isEmpty {
                DashboardCard(title: "측정 기록", symbol: "chart.xyaxis.line", minimumHeight: 190,
                              helpText: "최근 30건의 속도 측정 결과가 이 Mac에 저장됩니다.",
                              actionTitle: "기록 삭제", actionSymbol: "trash",
                              actionDisabled: model.isTestingSpeed, action: { confirmClearHistory = true }) {
                    SpeedHistoryChart(samples: model.speedTestHistory)
                }
                .alert("측정 기록을 모두 삭제할까요?", isPresented: $confirmClearHistory) {
                    Button("취소", role: .cancel) {}
                    Button("삭제", role: .destructive) { model.clearSpeedTestHistory() }
                } message: {
                    Text("이 Mac에 저장된 측정 기록 \(model.speedTestHistory.count)건을 삭제합니다. 되돌릴 수 없습니다.")
                }
            }
            if !model.wifiEnabled && !model.ethernetConnected {
                HStack(spacing: 12) {
                    Image(systemName: "network.slash").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("네트워크 연결 없음").fontWeight(.medium)
                        Text("연결 후 다시 확인하면 속도 측정을 사용할 수 있습니다.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("다시 확인") { model.refresh() }.controlSize(.small)
                }
                .padding(12)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 240), spacing: 16), count: 2), spacing: 16) {
                DashboardCard(title: "Wi-Fi", symbol: "wifi", minimumHeight: 160, isEnabled: Binding(
                    get: { model.wifiEnabled },
                    set: { model.setWiFiEnabled($0) }
                ), helpText: "오른쪽 스위치로 Wi‑Fi를 켜거나 끕니다. 연결된 네트워크, IP 주소, 링크 속도와 신호 세기를 확인할 수 있습니다.") {
                LabeledContent("네트워크", value: model.wifiEnabled ? model.networkName : "연결 안 됨")
                LabeledContent("IP 주소", value: model.wifiEnabled ? model.ipAddress : "—")
                LabeledContent("링크 속도", value: model.wifiEnabled ? String(format: "%.0f Mbps", model.wifiRate) : "—")
                LabeledContent("신호 세기", value: model.wifiEnabled ? "\(model.wifiRSSI) dBm" : "—")
                }
                DashboardCard(title: "유선 네트워크", symbol: "cable.connector", minimumHeight: 160, helpText: "연결된 이더넷 어댑터와 링크 상태를 확인합니다. 협상 속도는 공유기와 Mac 사이의 최대 연결 속도입니다.") {
                LabeledContent("어댑터", value: model.ethernetName)
                Divider()
                LabeledContent("상태", value: model.ethernetConnected ? "연결됨" : "연결 안 됨")
                Divider()
                LabeledContent("협상 속도", value: model.ethernetSpeed)
                }
            }
        }
    }
}

struct SpeedHistoryChart: View {
    let samples: [SpeedTestSample]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var previous = Set<UUID>()
    @State private var progress = 0.0

    var body: some View {
        SpeedLines(samples: samples, previous: previous, progress: reduceMotion ? 1 : progress)
            .task(id: samples.map(\.id)) {
                let ids = Set(samples.map(\.id))
                progress = 0
                await Task.yield()
                guard !Task.isCancelled else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.55)) {
                    progress = 1
                } completion: {
                    previous = ids
                }
            }
    }
}

// Animate the input values once so the point symbols and lines share each frame.
private struct SpeedLines: View, Animatable {
    let samples: [SpeedTestSample]
    let previous: Set<UUID>
    var progress: Double
    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let peak = samples.reduce(1.0) { max($0, $1.downloadMbps, $1.uploadMbps) }
        Chart(samples) { sample in
            let scale = previous.contains(sample.id) ? 1 : progress
            LineMark(x: .value("시간", sample.date), y: .value("다운로드", sample.downloadMbps * scale))
                .foregroundStyle(by: .value("항목", "다운로드"))
                .symbol(by: .value("항목", "다운로드"))
            LineMark(x: .value("시간", sample.date), y: .value("업로드", sample.uploadMbps * scale))
                .foregroundStyle(by: .value("항목", "업로드"))
                .symbol(by: .value("항목", "업로드"))
        }
        .chartYScale(domain: 0...(peak * 1.1))
        .chartYAxisLabel("Mbps")
        .frame(height: 125)
        .transaction { $0.animation = nil }
    }
}

struct MetricValue: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.system(.title3, design: .rounded, weight: .semibold)).monospacedDigit().lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
