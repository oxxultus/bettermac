import SwiftUI

struct SummaryTimerCard: View {
    @ObservedObject var model: AppModel
    let compact: Bool
    @State private var showsTimer = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                SummaryHeading(item: .zolpidem, title: "잠자기 방지", color: .indigo)
                Spacer()
                Text(model.preventSleep ? "켜짐" : "꺼짐").font(.caption.weight(.medium))
                    .foregroundStyle(model.preventSleep ? Color.indigo : .secondary)
            }
            Button { showsTimer = true } label: {
                VStack(spacing: 0) {
                    Group {
                        if !model.preventSleep { clock(seconds: 0) }
                        else if let end = model.preventSleepUntil {
                            TimelineView(.periodic(from: .now, by: 1)) { context in
                                clock(seconds: max(0, Int(ceil(end.timeIntervalSince(context.date)))))
                            }
                        } else {
                            Text("∞").font(.system(size: 46, weight: .medium, design: .rounded))
                                .foregroundStyle(.indigo).accessibilityLabel("무기한")
                        }
                    }.frame(maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("졸피뎀 시간 선택, 사용자 지정 또는 종료")
            .popover(isPresented: $showsTimer) {
                ScrollView { CaffeineView().environmentObject(model).padding(12) }
                    .frame(width: 560, height: min(650, (NSScreen.main?.visibleFrame.height ?? 800) - 80))
            }
            HStack(spacing: 6) {
                if model.preventSleep {
                    quickAction("중지", symbol: "stop.fill", tint: .red) { model.stopPreventSleep() }
                } else {
                    quickAction("30분") { model.startPreventSleep(minutes: 30) }
                    quickAction("1시간") { model.startPreventSleep(minutes: 60) }
                }
                quickAction(model.preventSleep ? "시간 변경" : "설정", symbol: "slider.horizontal.3") { showsTimer = true }
            }
        }
        .summarySurface()
    }

    private func quickAction(_ label: String, symbol: String? = nil, tint: Color = .indigo,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 3) {
                if let symbol { Image(systemName: symbol) }
                Text(label).fixedSize()
            }
            .font(.caption.weight(.semibold)).foregroundStyle(tint)
            .frame(maxWidth: .infinity, minHeight: 28)
            .background(tint.opacity(0.10), in: RoundedRectangle(cornerRadius: 9))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("잠자기 방지 " + label)
    }

    private func clock(seconds: Int) -> some View {
        let time = String(format: "%02d:%02d:%02d", seconds / 3600, seconds / 60 % 60, seconds % 60)
        return VStack(spacing: 2) {
            Text(time).font(.system(size: compact ? 31 : 41, weight: .medium, design: .rounded))
                .monospacedDigit().foregroundStyle(model.preventSleep ? Color.indigo : .primary)
            HStack(spacing: 0) {
                ForEach(["시간", "분", "초"], id: \.self) { label in
                    Text(label).frame(maxWidth: .infinity)
                }
            }
            .font(.caption2).foregroundStyle(.secondary).frame(width: compact ? 150 : 202)
        }
        .accessibilityElement(children: .ignore).accessibilityLabel("남은 시간 \(time)")
    }
}

struct SummaryNetworkCard: View {
    @ObservedObject var model: AppModel
    let compact: Bool

    private var lastResult: String? {
        guard let last = model.speedTestHistory.last else { return nil }
        return String(format: "↓ %.1f  ↑ %.1f", last.downloadMbps, last.uploadMbps)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 4) {
                SummaryHeading(item: .networkSpeed, title: "네트워크", color: .blue)
                Spacer(minLength: 0)
                Text("실시간 · Mbps").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: compact ? 12 : 24) {
                metric("수신", value: model.liveDownloadMbps, symbol: "arrow.down.left", color: .blue, key: \.received)
                metric("송신", value: model.liveUploadMbps, symbol: "arrow.up.right", color: .teal, key: \.sent)
            }
            .frame(maxHeight: .infinity)
            if model.isTestingSpeed {
                ProgressView(value: model.speedTestProgress).controlSize(.small)
                    .accessibilityLabel("속도 측정 진행률")
            } else { Divider() }
            HStack(spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    if model.isTestingSpeed {
                        Text("\(model.speedTestPhase) 측정 중")
                    } else if model.speedTestPhase == "오류" || model.speedTestPhase == "취소" {
                        Text(model.speedTestResult ?? model.speedTestPhase)
                    } else if let lastResult {
                        if compact, let last = model.speedTestHistory.last {
                            Text(String(format: "측정 ↓ %.1f", last.downloadMbps))
                            Text(String(format: "측정 ↑ %.1f", last.uploadMbps))
                        } else { Text("최근 측정   \(lastResult) Mbps") }
                    }
                    Text(compact ? "측정당 약 45 MB" : "Cloudflare · 약 45 MB")
                }
                .font(compact ? .caption2 : .caption)
                .foregroundStyle(.secondary).monospacedDigit().lineLimit(1)
                .help(model.speedTestHistory.last?.date.formatted() ?? "인터넷 속도 측정")
                Spacer(minLength: 0)
                Button {
                    if model.isTestingSpeed { model.cancelSpeedTest() } else { model.runSpeedTest() }
                } label: {
                    Label(model.isTestingSpeed ? "취소" : "속도 측정", systemImage: model.isTestingSpeed ? "stop.fill" : "speedometer")
                        .font(.caption.weight(.medium)).padding(.horizontal, 9).frame(height: 27)
                        .background(.primary.opacity(0.055), in: RoundedRectangle(cornerRadius: 9))
                }
                .buttonStyle(.plain)
                .disabled(!model.isTestingSpeed && !model.wifiEnabled && !model.ethernetConnected)
                .help(model.isTestingSpeed ? "측정 취소" : "Cloudflare에 접속 IP가 전달되며 약 45 MB를 사용합니다.")
            }
            .padding(.top, 6)
        }
        .summarySurface()
    }

    private func metric(_ title: String, value: Double?, symbol: String, color: Color,
                        key: KeyPath<TrafficSample, Double>) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Image(systemName: symbol).foregroundStyle(color)
                Text(title).foregroundStyle(.secondary)
            }
            .font(.caption.weight(.semibold))
            Text(value.map { String(format: $0 >= 100 ? "%.0f" : "%.2f", $0) } ?? "—")
                .font(.system(size: compact ? 20 : 24, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1)
            TrafficTrace(samples: model.trafficHistory, key: key, color: color)
                .frame(height: compact ? 14 : 24).accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct TrafficTrace: View {
    let samples: [TrafficSample]
    let key: KeyPath<TrafficSample, Double>
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard let first = samples.first, let last = samples.last, last.time > first.time else { return }
            let peak = max(0.1, samples.map { $0[keyPath: key] }.max() ?? 0)
            let duration = last.time.timeIntervalSince(first.time)
            var path = Path()
            for sample in samples {
                let point = CGPoint(x: size.width * sample.time.timeIntervalSince(first.time) / duration,
                                    y: 1 + (size.height - 3) * (1 - sample[keyPath: key] / peak))
                if path.isEmpty { path.move(to: point) } else { path.addLine(to: point) }
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            path.addLine(to: CGPoint(x: size.width, y: size.height))
            path.addLine(to: CGPoint(x: 0, y: size.height))
            path.closeSubpath()
            context.fill(path, with: .linearGradient(Gradient(colors: [color.opacity(0.22), color.opacity(0.025)]),
                startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
        }
    }
}
