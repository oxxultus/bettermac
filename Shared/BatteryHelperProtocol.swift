import Foundation

let batteryHelperMachService = "com.bettermac.battery-helper-v5"

@objc protocol BatteryHelperProtocol {
    func status(reply: @escaping (String, Bool, Int) -> Void)
    func currentPolicy(reply: @escaping (Bool, Int, Int, Double, Bool, Bool) -> Void)
    func updatePolicy(
        enabled: Bool,
        upperLimit: Int,
        lowerLimit: Int,
        temperatureLimit: Double,
        autoDischarge: Bool,
        calibrationMode: Bool,
        clamshellDischarge: Bool,
        sailingMode: Bool,
        reply: @escaping (Bool, String) -> Void
    )
    func renewLidTimer(seconds: Double, reply: @escaping (Bool, String) -> Void)
    func renewDischarge(active: Bool, externalDisplay: Bool, reply: @escaping (Bool, String) -> Void)
    func restoreCharging(reply: @escaping (Bool, String) -> Void)
}
