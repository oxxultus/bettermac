/// An instruction for the two backends, never a claim about observed charging.
public struct ChargePolicy: Equatable {
    public let enabled: Bool
    public let upper: Int
    public let lower: Int
    public let temperature: Double
    public let autoDischarge: Bool
    public let calibrationMode: Bool
    public let clamshellDischarge: Bool
    public let sailingMode: Bool
    public let nativeLimit: Int?

    public init(limit: Double, protection: Bool, allowBelow80: Bool, nativeAvailable: Bool,
                thermalProtection: Bool, temperature: Double, sailing: Bool, sailingRange: Double,
                discharge: Bool, clamshell: Bool, calibration: Bool) {
        enabled = protection || thermalProtection || calibration
        let requested = protection && !calibration ? Int(limit.rounded()) : 100
        upper = nativeAvailable ? max(allowBelow80 ? 30 : 80, requested) : Int(limit)
        // Sub-80 limits belong to the helper. A native 100% write would undo them.
        nativeLimit = nativeAvailable && upper >= 80 ? upper : nil
        lower = min(upper - 5, max(20, Int(limit - (sailing ? sailingRange : 5))))
        self.temperature = thermalProtection ? temperature : 0
        autoDischarge = discharge && protection && !calibration
        calibrationMode = calibration
        clamshellDischarge = clamshell
        sailingMode = sailing && protection
    }
}
