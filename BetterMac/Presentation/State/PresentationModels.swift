import Foundation

struct BatterySample: Identifiable {
    let id = UUID()
    let date: Date
    let level: Int
    let temperature: Double?
}

struct TrafficSample {
    let time: Date
    let received: Double
    let sent: Double
}

struct SpeedTestSample: Identifiable, Codable {
    let id: UUID
    let date: Date
    let downloadMbps: Double
    let uploadMbps: Double
    let latencyMs: Double
}

enum SleepPreventionDuration: Int, CaseIterable, Identifiable {
    case fifteenMinutes = 15
    case thirtyMinutes = 30
    case oneHour = 60
    case twoHours = 120
    case fourHours = 240
    case eightHours = 480
    case twelveHours = 720

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .fifteenMinutes: "15분"
        case .thirtyMinutes: "30분"
        case .oneHour: "1시간"
        case .twoHours: "2시간"
        case .fourHours: "4시간"
        case .eightHours: "8시간"
        case .twelveHours: "12시간"
        }
    }
}

struct AppNotification: Identifiable, Equatable {
    enum Kind { case success, warning, error }
    let id = UUID()
    let title: String
    let message: String
    let date = Date()
    let kind: Kind
    var isRead = false
    var duration: TimeInterval { kind == .success ? 3 : 7 }
}
