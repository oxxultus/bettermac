public struct FanCommand: Equatable {
    public let index: Int
    public let automatic: Bool
    public let targetRPM: Int

    public init(index: Int, automatic: Bool, rpm: Int, minimum: Int, maximum: Int) {
        self.index = index
        self.automatic = automatic
        targetRPM = min(max(rpm, minimum), maximum)
    }

    public init(index: Int, ratio: Double, minimum: Int, maximum: Int) {
        let fraction = ratio.isFinite ? min(max(ratio, 0), 1) : 0
        let rpm = Double(minimum) + fraction * (Double(maximum) - Double(minimum))
        self.init(index: index, automatic: false, rpm: Int(rpm.rounded()), minimum: minimum, maximum: maximum)
    }
}
