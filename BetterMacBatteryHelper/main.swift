import Foundation

final class BatteryHelperService: NSObject, BatteryHelperProtocol, NSXPCListenerDelegate {
    private let clientID = UUID()

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        connection.exportedInterface = NSXPCInterface(with: BatteryHelperProtocol.self)
        let client = BatteryHelperService()
        connection.exportedObject = client
        connection.invalidationHandler = { [id = client.clientID] in
            BatteryPolicyController.shared.cancelLidTimer(for: id)
        }
        connection.resume()
        return true
    }

    func status(reply: @escaping (String, Bool, Int) -> Void) {
        do {
            let disabled = try SMCController.chargingDisabled()
            reply(BatteryPolicyController.shared.runtimeMessage(), disabled, 0)
        } catch {
            reply(error.localizedDescription, false, 1)
        }
    }

    func currentPolicy(reply: @escaping (Bool, Int, Int, Double, Bool, Bool) -> Void) {
        let policy = BatteryPolicyController.shared.currentPolicy()
        reply(policy.enabled, policy.upperLimit, policy.lowerLimit, policy.temperatureLimit, policy.autoDischarge, policy.calibrationMode)
    }

    func updatePolicy(enabled: Bool, upperLimit: Int, lowerLimit: Int, temperatureLimit: Double, autoDischarge: Bool, calibrationMode: Bool, clamshellDischarge: Bool, sailingMode: Bool, reply: @escaping (Bool, String) -> Void) {
        do {
            try BatteryPolicyController.shared.update(BatteryPolicy(
                enabled: enabled,
                upperLimit: upperLimit,
                lowerLimit: lowerLimit,
                temperatureLimit: temperatureLimit,
                autoDischarge: autoDischarge,
                calibrationMode: calibrationMode,
                clamshellDischarge: clamshellDischarge,
                sailingMode: sailingMode
            ))
            reply(true, "정책 적용됨")
        } catch {
            reply(false, error.localizedDescription)
        }
    }

    func renewLidTimer(seconds: Double, reply: @escaping (Bool, String) -> Void) {
        do {
            try BatteryPolicyController.shared.renewLidTimer(for: clientID, seconds: seconds)
            reply(true, "")
        } catch {
            reply(false, error.localizedDescription)
        }
    }

    func renewDischarge(active: Bool, externalDisplay: Bool, reply: @escaping (Bool, String) -> Void) {
        do {
            let message = try BatteryPolicyController.shared.renewDischarge(active: active, externalDisplay: externalDisplay)
            reply(true, message)
        } catch {
            reply(false, error.localizedDescription)
        }
    }

    func restoreCharging(reply: @escaping (Bool, String) -> Void) {
        do {
            try BatteryPolicyController.shared.restore()
            reply(true, "충전 복구됨")
        } catch {
            reply(false, error.localizedDescription)
        }
    }

}

let listener = NSXPCListener(machServiceName: BundledHelper.waitForHandoff(batteryHelperMachService))
HelperTrust.restrictClients(of: listener)
let service = BatteryHelperService()
BatteryPolicyController.shared.start()
signal(SIGTERM, SIG_IGN)
let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global(qos: .userInitiated))
termination.setEventHandler {
    listener.invalidate()
    do { try BatteryPolicyController.shared.prepareToStop(); exit(0) }
    catch { NSLog("Battery helper shutdown recovery: %@", error.localizedDescription); exit(1) }
}
termination.resume()
listener.delegate = service
listener.resume()
RunLoop.current.run()
