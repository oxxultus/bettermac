import Foundation

@main struct BatteryLimitObservationTests {
    static func main() {
        var observation = BatteryLimitObservation()
        func sample(_ time: Double, level: Int = 71, connected: Bool? = true,
                    charging: Bool = false, current: Int = 0, valid: Bool = true) {
            observation.observe(level: level, connected: connected, charging: charging,
                                current: current, valid: valid, now: time)
        }
        observation.begin(target: 70, now: 0)
        sample(0, charging: true, current: 5700)
        precondition(observation.state == .waiting)
        sample(119, charging: true, current: 5700)
        precondition(observation.state == .waiting)
        sample(120, charging: true, current: 5700)
        precondition(observation.state == .delayed)
        // Accepted request and a single non-charging sample are not confirmation.
        sample(121, current: -945)
        precondition(observation.state == .delayed)
        sample(126, current: -945)
        precondition(observation.state == .observed)
        sample(130, charging: true, current: 1000)
        precondition(observation.state == .waiting)
        sample(250, charging: true, current: 1000)
        precondition(observation.state == .delayed)

        // Disconnection/missing telemetry cannot manufacture success.
        sample(251, connected: false)
        precondition(observation.state == .unavailable)
        sample(252, valid: false)
        precondition(observation.state == .unavailable)
        sample(260, connected: nil)
        precondition(observation.state == .unavailable)
        sample(270)
        precondition(observation.state == .waiting)
        sample(275)
        precondition(observation.state == .observed)

        // Below-limit operation makes no claim about enforcement; target changes reset evidence.
        sample(280, level: 69, charging: true, current: 3000)
        precondition(observation.state == .belowLimit)
        sample(300, level: 70, charging: true, current: 3000)
        precondition(observation.state == .waiting)
        observation.begin(target: 75, now: 310)
        sample(310)
        precondition(observation.state == .belowLimit)
        observation.begin(target: nil, now: 320)
        sample(330)
        precondition(observation.state == .idle && observation.message == nil)

        // Conflicting current/charging readings and flapping must not pass the stable window.
        observation.begin(target: 70, now: 400)
        sample(400)
        sample(404, current: 100)
        sample(405)
        sample(409)
        precondition(observation.state == .waiting)
        sample(410)
        precondition(observation.state == .observed)
        print("Battery observation: 4 grouped scenarios passed")
    }
}
