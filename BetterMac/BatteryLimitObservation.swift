import Foundation

enum BatteryPowerState: String {
    case charging = "충전 중"
    case adapter = "어댑터 사용"
    case automatic = "자동 방전 중"
    case battery = "배터리 사용"
    case unknown = "상태 확인 중"

    init(source: String, charging: Bool, current: Int, adapterCutConfirmed: Bool) {
        if source == "알 수 없음" || source == "확인 중" { self = .unknown }
        else if charging { self = .charging }
        else if current < -100 { self = adapterCutConfirmed ? .automatic : .battery }
        else { self = source == "전원 어댑터" ? .adapter : .battery }
    }
}

// The user preference survives a temporary pause in the helper policy.
enum BatteryGauging: Equatable {
    case unknown, inactive, active(Int)

    init(reading: Int) {
        switch reading {
        case 0: self = .inactive
        case 1...100: self = .active(reading)
        default: self = .unknown
        }
    }

    var target: Int? {
        if case .active(let value) = self { return value }
        return nil
    }

    func permitsDischarge(requested: Bool) -> Bool { requested && self == .inactive }
}

/// Observations describe current behavior, not proof that this app caused it.
struct BatteryLimitObservation {
    enum State: Equatable { case idle, waiting, delayed, belowLimit, unavailable, observed, systemGauging, aboveLimit }
    private(set) var target: Int?
    private(set) var state: State = .idle
    private var waitingSince: TimeInterval?
    private var stoppedSince: TimeInterval?

    mutating func begin(target: Int?, now: TimeInterval) {
        self.target = target
        state = target == nil ? .idle : .waiting
        waitingSince = now
        stoppedSince = nil
    }

    mutating func observe(level: Int, connected: Bool?, charging: Bool, current: Int,
                          valid: Bool, now: TimeInterval, gaugingLimit: Int? = nil) {
        guard let target else { state = .idle; return }
        guard valid, connected == true else {
            state = .unavailable
            stoppedSince = nil
            waitingSince = nil
            return
        }
        if gaugingLimit == target {
            state = .systemGauging
            stoppedSince = nil
            waitingSince = nil
            return
        }
        guard level >= target else {
            state = .belowLimit
            stoppedSince = nil
            waitingSince = nil
            return
        }
        if waitingSince == nil { waitingSince = now }
        if !charging && current <= 0 {
            if stoppedSince == nil { stoppedSince = now }
            if now - stoppedSince! >= 5 {
                // Allow one point of SOC rounding, but never credit a full charge to a lower limit.
                state = level > target + 1 || (level == 100 && target < 100) ? .aboveLimit : .observed
                waitingSince = nil
                return
            }
        } else {
            stoppedSince = nil
        }
        state = now - waitingSince! >= 120 ? .delayed : .waiting
    }

    var message: String? {
        guard let target else { return nil }
        switch state {
        case .idle: return nil
        case .waiting: return "상한 \(target)% 설정 전달됨 · 실제 충전 중지 확인 중"
        case .delayed: return "상한 \(target)% 적용 확인 지연 · 2분 내 충전 중지를 확인하지 못했습니다. 설정은 유지되며 상태 확인을 계속합니다."
        case .belowLimit: return "상한 \(target)% 설정 전달됨 · 상한 도달 후 충전 중지 여부를 확인합니다."
        case .unavailable: return "상한 \(target)% 설정 유지 · 어댑터 연결과 배터리 측정값이 있어야 적용 상태를 확인할 수 있습니다."
        case .observed: return "상한 \(target)% 부근에서 충전 중지 관측됨"
        case .systemGauging: return "macOS가 배터리 잔량을 보정하기 위해 일시적으로 100%까지 충전합니다. 설정한 상한 \(target)%는 유지됩니다."
        case .aboveLimit: return "충전은 멈췄지만 잔량이 상한 \(target)%를 초과했습니다. 상한에서 충전이 멈추는지는 아직 확인되지 않았습니다."
        }
    }
}
