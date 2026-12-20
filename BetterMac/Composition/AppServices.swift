import BetterMacApplication

struct AppServices {
    let battery: any BatteryConnection
    let fan: any FanConnection
    let charge: ApplyChargePolicy
    let fans: ControlFans
    let helpers: ManageHelpers
    let environment: any HelperEnvironment

    init(battery: any BatteryConnection, fan: any FanConnection, environment: any HelperEnvironment) {
        self.battery = battery
        self.fan = fan
        self.environment = environment
        helpers = ManageHelpers(registry: environment)
        charge = ApplyChargePolicy(port: battery)
        fans = ControlFans(port: fan)
    }

    static let live: AppServices = {
        let environment = MacHelperRegistry()
        let helpers = ManageHelpers(registry: environment)
        return AppServices(battery: BatteryHelperClient(helpers: helpers),
                           fan: FanHelperClient(helpers: helpers), environment: environment)
    }()
}
