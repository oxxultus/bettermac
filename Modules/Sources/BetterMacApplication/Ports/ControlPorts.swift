import BetterMacDomain

public protocol ChargeControlPort {
    func setNativeLimit(_ limit: Int) -> String?
    func submit(_ policy: ChargePolicy, completion: @escaping (Bool, String) -> Void)
}

public protocol FanControlPort {
    func submit(_ commands: [FanCommand], completion: @escaping (Bool, String) -> Void)
    func restore(completion: @escaping (Bool, String) -> Void)
}
