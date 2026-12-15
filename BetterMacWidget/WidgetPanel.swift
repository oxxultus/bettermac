import SwiftUI
import WidgetKit

struct WidgetPanel: View {
    @Environment(\.widgetFamily) private var family
    let kind: WidgetState.Kind
    let entry: ControlEntry

    var body: some View {
        Group {
            if let state = entry.state {
                switch kind {
                case .battery: battery(state, compact: false)
                case .turbine: fans(state, compact: false)
                case .caffeine: sleep(state.timer.at(entry.date), horizontal: false)
                case .overview:
                    let compact = family == .systemMedium
                    VStack(spacing: compact ? 8 : 16) {
                        HStack(spacing: 14) {
                            Link(destination: WidgetState.Kind.battery.url) { battery(state, compact: compact) }
                            Divider()
                            Link(destination: WidgetState.Kind.turbine.url) { fans(state, compact: compact) }
                        }
                        .buttonStyle(.plain)
                        Divider()
                        sleep(state.timer.at(entry.date), horizontal: compact)
                        if !compact {
                            Divider()
                            HStack {
                                Text("측정 시각")
                                Text(state.updated, style: .time)
                                Spacer()
                                refresh
                            }
                            .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Image(systemName: "macbook").font(.title2).foregroundStyle(.blue)
                    Text("BetterMac").font(.headline)
                    Text("앱을 열어 연결하세요").font(.caption).foregroundStyle(.secondary)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .monospacedDigit()
    }

    private var refresh: some View {
        Button(intent: WidgetControl(.refresh)) {
            Image(systemName: "arrow.clockwise").font(.caption.bold()).frame(width: 25, height: 25)
                .background(.quaternary, in: Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("측정값 새로고침")
    }

    private func heading(_ title: String, _ icon: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).foregroundStyle(color).widgetAccentable()
            Text(title).font(.subheadline.weight(.semibold))
            Spacer(minLength: 0)
            if kind == .battery || kind == .turbine { refresh }
        }
    }

    private func battery(_ state: WidgetState, compact: Bool) -> some View {
        let color = state.battery?.status.color ?? .secondary
        return VStack(alignment: .leading, spacing: compact ? 3 : 6) {
            heading("배터리", "battery.75percent", color)
            Spacer(minLength: 0)
            if let value = state.battery {
                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    Text("\(value.level)%").font(.system(size: compact ? 25 : 33, weight: .semibold, design: .rounded))
                    if !compact, let temp = value.temperature {
                        Spacer(minLength: 0)
                        Text("\(temp)°").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if !compact {
                    GeometryReader { proxy in
                        Capsule().fill(color.opacity(0.16))
                            .overlay(alignment: .leading) {
                                Capsule().fill(color).frame(width: proxy.size.width * CGFloat(value.level) / 100)
                            }
                    }
                    .frame(height: 6)
                    .accessibilityHidden(true)
                }
                HStack(spacing: 4) {
                    Circle().fill(color).frame(width: 6, height: 6)
                    Text(value.status.rawValue)
                    if !compact, let limit = value.limit { Text("· 상한 \(limit)%") }
                }.font(.caption).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.85)
            } else {
                Text(state.batteryNote).font(.subheadline).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }

    private func fans(_ state: WidgetState, compact: Bool) -> some View {
        VStack(alignment: .leading, spacing: compact ? 3 : 6) {
            heading("팬", "fan.fill", .teal)
            Spacer(minLength: 0)
            if let peak = state.fans.peak {
                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    Text(peak.formatted()).font(.system(size: compact ? 25 : 31, weight: .semibold, design: .rounded))
                    Text("RPM").font(.caption2.weight(.medium)).foregroundStyle(.secondary)
                }.accessibilityElement(children: .combine)
                .accessibilityLabel("가장 빠른 팬 \(peak) RPM")
                if !compact && state.fans.speeds.count > 1 {
                    HStack(spacing: 8) {
                        ForEach(Array(state.fans.speeds.prefix(2).enumerated()), id: \.offset) { index, rpm in
                            Label(rpm.formatted(), systemImage: "\(index + 1).circle")
                                .accessibilityLabel("\(index + 1)번 팬 \(rpm) RPM")
                        }
                    }.font(.caption2).lineLimit(1).minimumScaleFactor(0.85)
                }
            }
            Text(state.fans.status).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private func sleep(_ timer: WidgetState.Timer, horizontal: Bool) -> some View {
        let layout = horizontal ? AnyLayout(HStackLayout(spacing: 6)) : AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
        return layout {
            if horizontal {
                Image(systemName: "cup.and.saucer.fill").foregroundStyle(.blue).accessibilityLabel("잠자기 방지")
            } else {
                heading("잠자기 방지", "cup.and.saucer.fill", .blue)
                Spacer(minLength: 0)
            }
            Group {
                switch timer {
                case .disabled: Text("기능 꺼짐")
                case .idle: Text(horizontal ? "잠자기 방지" : "대기 중")
                case .running(let end?):
                    Text(timerInterval: entry.date...max(entry.date, end), countsDown: true, showsHours: true)
                        .multilineTextAlignment(.leading)
                case .running(nil): Text("∞").accessibilityLabel("계속 켜짐")
                }
            }
            .font(horizontal ? .subheadline.weight(.semibold) : .system(size: 26, weight: .semibold, design: .rounded))
            .frame(maxWidth: .infinity, alignment: .leading).lineLimit(1).minimumScaleFactor(0.8)
            if timer != .disabled {
                HStack(spacing: 6) {
                    if case .running = timer {
                        action("중지", .stop, .orange)
                    } else {
                        action("30분", .halfHour, .blue)
                        action("1시간", .hour, .blue)
                    }
                }.frame(maxWidth: horizontal ? (timer == .idle ? 124 : 62) : .infinity)
            }
        }
    }

    private func action(_ title: String, _ intent: WidgetAction, _ color: Color) -> some View {
        Button(intent: WidgetControl(intent)) {
            Text(title).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 30)
                .foregroundStyle(color).background(color.opacity(0.14), in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(intent == .stop ? "잠자기 방지 중지" : "잠자기 방지 \(title) 시작")
    }
}
