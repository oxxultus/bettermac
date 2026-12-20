import Foundation

let listener = NSXPCListener(machServiceName: BundledHelper.waitForHandoff(fanHelperMachService))
HelperTrust.restrictClients(of: listener)
let service = FanHelperService()
signal(SIGTERM, SIG_IGN)
let termination = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .global(qos: .userInitiated))
termination.setEventHandler {
    listener.invalidate()
    do { try service.prepareToStop(); exit(0) }
    catch { NSLog("Fan helper shutdown recovery: %@", error.localizedDescription); exit(1) }
}
termination.resume()
listener.delegate = service
listener.resume()
RunLoop.current.run()
