import Foundation

/// Observations describe current behavior, not proof that this app caused it.
struct BatteryLimitObservation {
    enum State: Equatable { case idle, waiting, delayed, belowLimit, unavailable, observed }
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
                          valid: Bool, now: TimeInterval) {
        guard let target else { state = .idle; return }
        guard valid, connected == true else {
            state = .unavailable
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
                state = .observed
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
        case .observed: return "상한 \(target)% 이상에서 충전 중지 관측됨"
        }
    }
}
