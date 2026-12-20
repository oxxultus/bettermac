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
        // Inflow inhibition can mask both power-source flags on a plugged-in Mac.
        var port: [String: Any] = ["ExternalConnected": false, "AppleRawExternalConnected": false,
                                   "ChargerCount": 1, "AppleRawAdapterDetails": [["AdapterVoltage": 20000, "Watts": 55]]]
        precondition(DischargeCycle.adapterPresent(in: port))
        port["ChargerCount"] = 0
        precondition(!DischargeCycle.adapterPresent(in: port))
        precondition(!DischargeCycle.adapterPresent(in: ["ChargerCount": 1]))
        precondition(DischargeCycle.adapterPresent(in: ["ExternalConnected": true]))

        var cycle = DischargeCycle()
        func request(_ now: Double, _ level: Int = 100, _ gauging: BatteryGauging = .active(65),
                     plugged: Bool = true, full: Bool = true, charging: Bool = false, current: Int = 0) -> Bool {
            cycle.request(gauging: gauging, level: level, upper: 65, pluggedIn: plugged, valid: true,
                          full: full, charging: charging, current: current, now: now)
        }
        precondition(!request(0, full: false) && !request(12, charging: true) && !request(20, current: 100))
        precondition(!request(30) && !request(39) && !request(40, plugged: false))
        precondition(!request(41) && request(51))
        precondition(request(56, 99, full: false, current: -2050))
        precondition(!request(61, 98, .unknown) && request(66, 66))
        precondition(!request(71, 65) && !request(80) && !request(95))
        precondition(request(100, 66, .inactive) && !request(105, 65, .inactive))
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
        func power(_ current: Int, level: Int = 71, limit: Int? = 65, present: Bool = true,
                   source: String = "전원 어댑터", charging: Bool = false) -> BatteryPowerState {
            BatteryPowerState(source: source, charging: charging, current: current,
                              adapterPresent: present, level: level, automaticDischargeLimit: limit)
        }
        precondition(power(-1777) == .automatic && power(-101, source: "배터리 사용 중") == .automatic)
        precondition(power(-1777, present: false) == .battery && power(-1777, limit: nil) == .battery)
        precondition(power(-101, level: 65) == .battery && power(-101, limit: 80) == .battery)
        precondition(power(-100) == .adapter && power(0, level: 65) == .adapter)
        precondition(power(-1200, charging: true) == .charging && power(1200, charging: true) == .charging)
        precondition(power(-1200, source: "알 수 없음") == .unknown && power(-1200, level: 101) == .battery)
        print("Battery observation and source attribution: 6 grouped scenarios passed")
    }
}
