import Foundation

@main struct WidgetTests {
    static func main() throws {
        let now = Date(timeIntervalSince1970: 1000)
        var state = WidgetState(timer: .running(until: now), battery: nil, batteryNote: "내장 배터리 없음",
                                fans: .init(speeds: [], status: "팬 없는 모델"), updated: now)
        let data = try JSONEncoder().encode(state)
        let decoded = try JSONDecoder().decode(WidgetState.self, from: data)
        precondition(decoded == state && decoded.fans.peak == nil)
        precondition(state.timer.at(now) == .idle && state.timer.at(now.addingTimeInterval(-1)) == state.timer)
        precondition(WidgetState.Timer.running(until: nil).at(now) == .running(until: nil))
        precondition(WidgetState.Timer.disabled.at(now) == .disabled)
        let next = WidgetState(timer: .idle, battery: .init(level: 65, status: .adapter, limit: 65, temperature: nil),
                               batteryNote: "", fans: .init(speeds: [0, 1920], status: "자동 제어"), updated: now)
        precondition(next.fans.peak == 1920 && next.shouldReload(after: state, lastReload: now))
        state = next
        state.updated = now.addingTimeInterval(30)
        precondition(!state.shouldReload(after: next, lastReload: now))
        state.updated = now.addingTimeInterval(900)
        precondition(state.shouldReload(after: next, lastReload: now))
        for kind in WidgetState.Kind.allCases { precondition(WidgetState.Kind(url: kind.url) == kind) }
        precondition(WidgetState.Kind(url: URL(string: "bettermac://widget/stop")!) == nil)
        precondition(WidgetState.Kind(url: URL(string: "https://widget/battery")!) == nil)
        print("Widget state, expiration, refresh budget and navigation passed")
    }
}
