import AppIntents

enum WidgetAction: String, AppEnum {
    case halfHour, hour, stop, refresh
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "빠른 제어"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .halfHour: "30분 시작", .hour: "1시간 시작", .stop: "타이머 중지", .refresh: "상태 새로고침"
    ]
}

struct WidgetControl: AppIntent {
    static let title: LocalizedStringResource = "BetterMac 빠른 제어"
    static let isDiscoverable = false
    @available(macOS 26.0, *)
    static var supportedModes: IntentModes { .foreground(.dynamic) }

    @Parameter(title: "동작") var action: WidgetAction
    init() {}
    init(_ action: WidgetAction) { self.action = action }

    @MainActor func perform() async throws -> some IntentResult {
        try execute()
        return .result()
    }

    @MainActor private func execute() throws {
        #if WIDGET_EXTENSION
        // Assertions must be owned by the persistent app process.
        throw ControlError.unavailable
        #else
        try AppModel.shared.performWidgetAction(action)
        #endif
    }

    enum ControlError: LocalizedError {
        case unavailable, failed
        var errorDescription: String? {
            switch self {
            case .unavailable: "BetterMac에서 해당 기능을 켜 주세요."
            case .failed: "변경을 확인하지 못했습니다. BetterMac에서 상태를 확인하세요."
            }
        }
    }
}

#if !WIDGET_EXTENSION
// On macOS 14/15, route the widget intent to the app without opening its UI.
extension WidgetControl: ForegroundContinuableIntent {}
#endif
