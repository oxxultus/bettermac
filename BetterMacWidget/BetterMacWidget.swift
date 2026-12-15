import SwiftUI
import WidgetKit

struct ControlEntry: TimelineEntry {
    let date: Date
    let state: WidgetState?

    static var example: Self {
        let now = Date.now
        return .init(date: now, state: .init(timer: .running(until: now.addingTimeInterval(1800)),
            battery: .init(level: 65, status: .adapter, limit: 65, temperature: 32),
            batteryNote: "", fans: .init(speeds: [1850, 1920], status: "자동 제어"), updated: now))
    }
}

struct ControlsProvider: TimelineProvider {
    func placeholder(in context: Context) -> ControlEntry { .example }

    func getSnapshot(in context: Context, completion: @escaping (ControlEntry) -> Void) {
        completion(context.isPreview ? .example : .init(date: .now, state: WidgetState.read()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<ControlEntry>) -> Void) {
        let now = Date.now
        let state = WidgetState.read()
        let refresh = now.addingTimeInterval(900)
        var entries = [ControlEntry(date: now, state: state)]
        if case .running(let end?) = state?.timer, end > now, end < refresh {
            entries.append(ControlEntry(date: end, state: state))
        }
        completion(Timeline(entries: entries, policy: .after(refresh)))
    }
}

private func configuration(_ kind: WidgetState.Kind, _ name: String, _ detail: String) -> some WidgetConfiguration {
    StaticConfiguration(kind: kind.id, provider: ControlsProvider()) { entry in
        WidgetPanel(kind: kind, entry: entry)
            .containerBackground(.background, for: .widget)
            .widgetURL(kind.url)
    }
    .configurationDisplayName(name)
    .description(detail)
    .supportedFamilies(kind == .overview ? [.systemMedium, .systemLarge] : [.systemSmall])
}

private struct SummaryWidget: Widget {
    var body: some WidgetConfiguration {
        configuration(.overview, "한눈에 보기", "배터리와 팬을 확인하고 잠자기 타이머를 제어합니다.")
    }
}

private struct BatteryWidget: Widget {
    var body: some WidgetConfiguration {
        configuration(.battery, "배터리", "잔량과 전원 상태, 설정한 충전 상한을 확인합니다.")
    }
}

private struct FanWidget: Widget {
    var body: some WidgetConfiguration {
        configuration(.turbine, "팬", "가장 빠른 팬의 속도와 제어 상태를 확인합니다.")
    }
}

private struct TimerWidget: Widget {
    var body: some WidgetConfiguration {
        configuration(.caffeine, "잠자기 방지", "30분이나 1시간 동안 Mac을 깨워 두거나 타이머를 중지합니다.")
    }
}

@main
struct BetterMacWidgets: WidgetBundle {
    var body: some Widget {
        SummaryWidget()
        BatteryWidget()
        FanWidget()
        TimerWidget()
    }
}
