import SwiftUI
import BetterMacDomain

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()
    var lastWidgetState: WidgetState?
    var lastWidgetReload = Date.distantPast
    var widgetFanRefreshPending = false
    @Published var selectedFeature: Feature = .overview
    @Published var disabledFeatures = storedDisabledFeatures()
    @Published var menuBarItems = MenuBarItem.load(from: .standard) {
        didSet { UserDefaults.standard.set(menuBarItems.map(\.rawValue), forKey: "MenuBarItems") }
    }
    @Published var menuBarWidths = MenuBarItem.loadWidths(from: .standard) {
        didSet { UserDefaults.standard.set(menuBarWidths, forKey: "MenuBarCardWidths") }
    }

    func menuBarWidth(_ item: MenuBarItem) -> Int { item.width(in: menuBarWidths) }

    let unsupportedFeatures = MacHardware.current.unavailable
    var hiddenFeatures: Set<Feature> { disabledFeatures.union(unsupportedFeatures) }

    var visibleMenuBarItems: [MenuBarItem] {
        menuBarItems.visible(disabled: hiddenFeatures, showChargeLimit: batteryProtection && chargeEnforcementAvailable)
    }

    func moveMenuBarItem(_ item: MenuBarItem, by offset: Int) {
        let visible = visibleMenuBarItems
        menuBarItems.move(item, by: offset, among: visible)
    }

    @Published var chargeLimit = min(max(storedDouble("BatteryChargeLimit", default: 65), 30), 100) { didSet { saveBatterySettings(); scheduleBatteryPolicyApply() } }
    @Published var batteryProtection = storedBool("BatteryProtection", default: true) {
        didSet {
            if batteryProtection && calibrationMode { calibrationMode = false }
            saveBatterySettings()
            scheduleBatteryPolicyApply()
        }
    }
    @Published var allowChargeLimitsBelow80 = storedBool("BatteryAllowLimitsBelow80", default: true) { didSet { saveBatterySettings(); scheduleBatteryPolicyApply() } }
    @Published var thermalProtection = storedBool("BatteryThermalProtection", default: true) { didSet { saveBatterySettings(); scheduleBatteryPolicyApply() } }
    @Published var thermalLimit = storedDouble("BatteryThermalLimit", default: 35) { didSet { saveBatterySettings(); scheduleBatteryPolicyApply() } }
    @Published var sailingMode = storedBool("BatterySailingMode", default: false) {
        didSet {
            if sailingMode && calibrationMode { calibrationMode = false }
            saveBatterySettings()
            scheduleBatteryPolicyApply()
        }
    }
    @Published var sailingRange = storedDouble("BatterySailingRange", default: 10) { didSet { saveBatterySettings(); scheduleBatteryPolicyApply() } }
    @Published var autoDischarge = storedBool("BatteryAutoDischarge", default: false) { didSet { saveBatterySettings(); scheduleBatteryPolicyApply() } }
    @Published var clamshellDischarge = storedBool("BatteryClamshellDischarge", default: false) { didSet { saveBatterySettings(); scheduleBatteryPolicyApply() } }
    @Published var autoDischargeTarget = min(max(storedDouble("BatteryAutoDischargeTarget", default: 60), 30), 95) { didSet { saveBatterySettings(); scheduleBatteryPolicyApply() } }
    @Published var calibrationMode = storedBool("BatteryCalibrationMode", default: false) {
        didSet {
            if calibrationMode {
                batteryProtection = false
                sailingMode = false
                autoDischarge = false
            }
            saveBatterySettings()
            scheduleBatteryPolicyApply()
        }
    }
    var displayFeatureEnabled: Bool { isFeatureEnabled(.display) }
    @Published var brightness = 68.0
    @Published var launchAtLogin = true
    @Published var menuBarOnly = UserDefaults.standard.object(forKey: "MenuBarOnly") as? Bool ?? true
    @Published var preventSleep = false
    @Published var preventSleepWithLidClosed = storedBool("PreventSleepWithLidClosed", default: false) {
        didSet {
            UserDefaults.standard.set(preventSleepWithLidClosed, forKey: "PreventSleepWithLidClosed")
            syncLidTimer()
        }
    }
    @Published var lidTimerMessage = ""
    var lidTimerRequested = false
    var lidTimerGeneration = 0
    var lidTimerInFlight = false
    @Published var preventSleepUntil: Date?
    @Published var preventSleepStartedAt: Date?
    @Published var wifiEnabled = true
    @Published var refreshRate = 60
    @Published var resolution = "2560 × 1440"

    @Published var batteryLevel = 0
    @Published var batteryAdapterPresent = false
    @Published var hasChargingTelemetry = false
    var displayedChargeLimit: Int {
        let minimum = nativeChargeLimitAvailable && !allowChargeLimitsBelow80 ? 80 : 30
        return max(minimum, Int(chargeLimit.rounded()))
    }
    var batteryPowerState: BatteryPowerState {
        let automatic = isProtectionActive && autoDischarge && !calibrationMode && hasChargingTelemetry
        return BatteryPowerState(source: batteryState, charging: isBatteryCharging, current: batteryCurrentMilliAmps,
                                 adapterPresent: batteryAdapterPresent, level: batteryLevel,
                                 automaticDischargeLimit: automatic ? displayedChargeLimit : nil)
    }
    var batteryPowerHelp: String {
        batteryPowerState == .automatic ? "어댑터 연결 · 상한 \(displayedChargeLimit)% 초과 · 방전 중"
            : batteryLimitObservation.message ?? batteryPowerStatus
    }
    var batteryPowerStatus: String { batteryPowerState.rawValue }
    @Published var batteryState = "확인 중"
    @Published var cycleCount: Int?
    @Published var batteryHealth: Int?
    @Published var batteryTemperature: Double?
    @Published var isBatteryCharging = false
    @Published var batteryCurrentMilliAmps = 0
    @Published var displayName = "디스플레이 확인 중"
    @Published var displayID: CGDirectDisplayID = 0
    @Published var displays: [DisplaySnapshot] = []
    @Published var displayPreview: DisplayPreview?
    @Published var changingDisplayProfile = false
    var virtualScreen: BMCVirtualScreen?
    var displayPreviewTask: Task<Void, Never>?
    @Published var hdrCapable = false
    @Published var networkName = "네트워크 확인 중"
    @Published var ipAddress = "—"
    @Published var wifiRate = 0.0
    @Published var wifiRSSI = 0
    @Published var ethernetName = "이더넷"
    @Published var ethernetConnected = false
    @Published var ethernetSpeed = "—"
    @Published var trafficHistory: [TrafficSample] = []
    var liveDownloadMbps: Double? { trafficHistory.last?.received }
    var liveUploadMbps: Double? { trafficHistory.last?.sent }
    @Published var speedTestResult: String?
    @Published var speedTestMbps: Double?
    @Published var speedTestUploadMbps: Double?
    @Published var speedTestLatencyMs: Double?
    @Published var speedTestProgress = 0.0
    @Published var speedTestPhase = "준비"
    @Published var speedTestHistory: [SpeedTestSample] = []
    @Published var isTestingSpeed = false
    @Published var systemMessage: String? {
        didSet {
            guard let message = systemMessage, !message.isEmpty else { return }
            recordNotification(message)
        }
    }
    @Published var notifications: [AppNotification] = []
    @Published var activeNotification: AppNotification?
    @Published var helperBatchStage: String?
    @Published var waitingForHelperApproval: Set<HelperKind> = []
    @Published var helpersToIntegrate: Set<HelperKind> = []
    var automaticHelperSetupPending = false
    var automaticHelperSetupInProgress = false
    @Published var batteryHelperState: HelperState = .notInstalled
    @Published var batteryHelperResponsive = false
    @Published var batteryHelperControlAvailable = false
    @Published var batteryHelperDiagnostic = ""
    @Published var nativeChargeLimitAvailable = false
    @Published var batteryHelperRevision = 0
    // Revision 7 still supports every charge and discharge command.
    var batteryPolicyNeedsUpdate: Bool { batteryHelperState == .enabled && batteryHelperRevision < 7 }
    var lidTimerSupported: Bool { batteryHelperState == .enabled && batteryHelperRevision >= 8 }
    @Published var batteryHelperUpdateAvailable = false
    @Published var batteryHelperUpdateInProgress = false
    @Published var batteryHelperUpdateStage = "관리자 승인 대기 중"
    @Published var batteryFeatureRequested = false
    @Published var batteryFeatureTransitioning = false
    @Published var batteryFeatureDisabling = false
    @Published var batteryLimitObservation = BatteryLimitObservation()
    @Published var batteryHistory: [BatterySample] = []
    @Published var fanHelperState: HelperState = .notInstalled
    @Published var fanHelperResponsive = false
    @Published var fanHelperUpdateAvailable = false
    @Published var fanHelperUpdateInProgress = false
    @Published var fanHelperUpdateStage = "관리자 승인 대기 중"
    @Published var fanFeatureRequested = false
    @Published var fanFeatureTransitioning = false
    @Published var fanFeatureDisabling = false
    @Published var thermalSensors: [ThermalSensorReading] = []
    @Published var fans: [FanReading] = []
    @Published var fanDiagnostic: String?
    @Published var fanCurveEnabled = storedBool("FanCurveEnabled", default: false) { didSet { UserDefaults.standard.set(fanCurveEnabled, forKey: "FanCurveEnabled") } }
    @Published var fanCurveLow = storedDouble("FanCurveLow", default: 45) { didSet { UserDefaults.standard.set(fanCurveLow, forKey: "FanCurveLow") } }
    @Published var fanCurveHigh = storedDouble("FanCurveHigh", default: 80) { didSet { UserDefaults.standard.set(fanCurveHigh, forKey: "FanCurveHigh") } }
    @Published var fanTargets: [Int: Double] = storedFanTargets() {
        didSet { UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: fanTargets.map { (String($0.key), $0.value) }), forKey: "FanTargets") }
    }
    @Published var fanManualModes: [Int: Bool] = storedFanModes() {
        didSet { UserDefaults.standard.set(Dictionary(uniqueKeysWithValues: fanManualModes.map { (String($0.key), $0.value) }), forKey: "FanManualModes") }
    }
    @Published var fanPresetInFlight = false
    var pendingFanPreset: (ratio: Double?, notifyOnSuccess: Bool, completion: (Bool) -> Void)?
    var restoredFanControlAfterLaunch = false
    var fanSnapshotFailureCount = 0
    var fanSnapshotInFlight = false
    var fanMonitorRefreshTask: Task<Void, Never>?
    var fanLifecycleGeneration = 0
    @Published var fanWritesInFlight = 0
    var fanAppliedTargets: [Int: Double] = [:]
    var fanHelperSessionID: String?
    var removingFanHelper = false
    var fanControlsBusy: Bool { fanFeatureTransitioning || fanPresetInFlight || fanWritesInFlight > 0 || fanHelperUpdateInProgress }
    var fanActivationAttempt = 0
    var fanActivationProbeInFlight = false
    var batteryActivationAttempt = 0
    var batteryDeactivationAttempt = 0
    var batteryDeactivationStartedAt: Date?
    var hasPersistedFanControl: Bool { UserDefaults.standard.object(forKey: "FanManualModes") != nil }
    var batteryPolicyApplyTask: Task<Void, Never>?
    var gaugingCheckStarted: TimeInterval?
    var systemGauging: BatteryGauging = .unknown
    var dischargeCycle = DischargeCycle()
    var dischargeRequested = false
    var dischargeGeneration = 0
    var preventSleepTask: Task<Void, Never>?
    var speedTestTask: Task<Void, Never>?
    var previousNetworkCounters: (received: UInt64, sent: UInt64, date: Date)?
    private var screenChangeObserver: NSObjectProtocol?
    var menuBarPresented = false {
        didSet {
            if menuBarPresented && !oldValue && visibleMenuBarItems.contains(.networkSpeed),
               let previousNetworkCounters, Date().timeIntervalSince(previousNetworkCounters.date) >= 5 {
                requestNetworkRefresh()
            }
        }
    }
    var networkRefreshInFlight = false
    var batteryProbeGeneration = 0
    var pollTick = 0
    var lastBatteryHistoryDate = Date.distantPast

    var isProtectionActive: Bool { isFeatureEnabled(.battery) && batteryProtection && chargeLimit < 100 }
    // Even the native-limit path submits a policy over XPC. Do not offer partial writes.
    var chargeEnforcementAvailable: Bool {
        MacHardware.current.hasInternalBattery && batteryHelperState == .enabled && batteryHelperControlAvailable
    }
    // The settings-based backend does not expose independent temperature or
    // restart-threshold control. Keep preferences, but do not advertise enforcement.
    var customChargeGuardsAvailable: Bool { ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 27 }
    var thermalControlAvailable: Bool { chargeEnforcementAvailable && !batteryPolicyNeedsUpdate }
    var forcedDischargeAvailable: Bool {
        batteryHelperState == .enabled && batteryHelperResponsive
    }
    var unreadNotificationCount: Int { notifications.lazy.filter { !$0.isRead }.count }
    var preventSleepStatus: String {
        guard preventSleep else { return "꺼짐" }
        guard let preventSleepUntil else { return "항상 켜짐" }
        return "\(preventSleepUntil.formatted(date: .omitted, time: .shortened))까지"
    }

    let services: AppServices

    init(services: AppServices = .live) {
        self.services = services
        if let data = UserDefaults.standard.data(forKey: "SpeedTestHistory"),
           let history = try? JSONDecoder().decode([SpeedTestSample].self, from: data) {
            speedTestHistory = history
        }
        batteryFeatureRequested = isFeatureEnabled(.battery)
        fanFeatureRequested = isFeatureEnabled(.turbine)
        refresh()
        if UserDefaults.standard.bool(forKey: "PreventSleepAlways") {
            startPreventSleep(minutes: nil)
        } else if let end = UserDefaults.standard.object(forKey: "PreventSleepUntil") as? Date, end > .now {
            let start = UserDefaults.standard.object(forKey: "PreventSleepStartedAt") as? Date ?? .now
            startPreventSleep(until: end, startedAt: min(start, .now))
        } else {
            UserDefaults.standard.removeObject(forKey: "PreventSleepUntil")
        }
        publishWidgetState(force: true)
        screenChangeObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.displayConfigurationChanged()
                if let self, self.dischargeRequested { self.observeBatteryLimit(self.services.battery.snapshot()) }
            }
        }
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.pollTick += 1
                self.resumeHelperSetupIfNeeded()
                self.syncLidTimer()
                let hasVisibleWindow = NSApplication.shared.windows.contains { $0.isVisible && $0.canBecomeKey }
                guard self.menuBarPresented || hasVisibleWindow || self.pollTick.isMultiple(of: 6) else {
                    if self.autoDischarge && self.batteryLimitObservation.target != nil {
                        self.observeBatteryLimit(self.services.battery.snapshot())
                    }
                    return
                }
                self.refresh(refreshDisplays: false, periodic: true)
            }
        }
    }
}
