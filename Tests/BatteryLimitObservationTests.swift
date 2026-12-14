import Foundation

@main struct BatteryLimitObservationTests {
    static func main() {
        var observation = BatteryLimitObservation()
        func sample(_ time: Double, level: Int = 71, connected: Bool? = true,
                    charging: Bool = false, current: Int = 0, valid: Bool = true, gauging: Int? = nil) {
            observation.observe(level: level, connected: connected, charging: charging,
                                current: current, valid: valid, now: time, gaugingLimit: gauging)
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
        // A temporary system override must match this target and clear on unplug or completion.
        precondition(!BatteryGauging(reading: 65).permitsDischarge(requested: true))
        precondition(!BatteryGauging(reading: -1).permitsDischarge(requested: true))
        precondition(!BatteryGauging(reading: 0).permitsDischarge(requested: false))
        precondition(BatteryGauging(reading: 0).permitsDischarge(requested: true))
        observation.begin(target: 65, now: 500)
        sample(500, level: 77, charging: true, current: 1200, gauging: 65)
        sample(631, level: 100, charging: true, current: 525, gauging: 65)
        precondition(observation.state == .systemGauging && observation.target == 65)
        sample(632, level: 100, connected: false, gauging: 65)
        precondition(observation.state == .unavailable)
        sample(633, level: 100, gauging: 65)
        sample(634, level: 100, gauging: 75)
        precondition(observation.state == .waiting)
        sample(639, level: 100)
        precondition(observation.state == .aboveLimit)
        sample(640, level: 65, charging: true, current: 450)
        sample(641, level: 65)
        sample(646, level: 65)
        precondition(observation.state == .observed)
        observation.begin(target: 99, now: 650)
        sample(650, level: 100)
        sample(655, level: 100)
        precondition(observation.state == .aboveLimit)
        func power(_ charge: Bool, _ current: Int, confirmed: Bool = false) -> BatteryPowerState {
            BatteryPowerState(source: "전원 어댑터", charging: charge, current: current, adapterCutConfirmed: confirmed)
        }
        precondition(power(true, 1200) == .charging && power(false, 0) == .adapter)
        precondition(power(false, -1200) == .battery && power(false, -1200, confirmed: true) == .automatic)
        precondition(power(false, 0, confirmed: true) == .adapter)
        print("Battery observation and source attribution: 6 grouped scenarios passed")
    }
}
