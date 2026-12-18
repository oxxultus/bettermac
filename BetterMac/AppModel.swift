import CoreAudio
import CoreGraphics
import SwiftUI

private func storedBool(_ key: String, default defaultValue: Bool) -> Bool {
    UserDefaults.standard.object(forKey: key) as? Bool ?? defaultValue
}

private func storedDouble(_ key: String, default defaultValue: Double) -> Double {
    UserDefaults.standard.object(forKey: key) as? Double ?? defaultValue
}

private func storedFanTargets() -> [Int: Double] {
    let values = UserDefaults.standard.dictionary(forKey: "FanTargets") as? [String: Double] ?? [:]
    return Dictionary(uniqueKeysWithValues: values.compactMap { key, value in Int(key).map { ($0, value) } })
}

private func storedFanModes() -> [Int: Bool] {
    let values = UserDefaults.standard.dictionary(forKey: "FanManualModes") as? [String: Bool] ?? [:]
    return Dictionary(uniqueKeysWithValues: values.compactMap { key, value in Int(key).map { ($0, value) } })
}

private func storedDisabledFeatures() -> Set<Feature> {
    let defaults = UserDefaults.standard
    if let values = defaults.stringArray(forKey: "DisabledFeatures") {
        return Set(values.compactMap(Feature.init(rawValue:)))
    }
    return defaults.object(forKey: "DisplayFeatureEnabled") as? Bool == false ? [.display] : []
}

struct BatterySample: Identifiable {
    let id = UUID()
    let date: Date
    let level: Int
    let temperature: Double?
}

struct TrafficSample {
    let time: Date
    let received: Double
    let sent: Double
}

struct SpeedTestSample: Identifiable, Codable {
    let id: UUID
    let date: Date
    let downloadMbps: Double
    let uploadMbps: Double
    let latencyMs: Double
}

enum SleepPreventionDuration: Int, CaseIterable, Identifiable {
    case fifteenMinutes = 15
    case thirtyMinutes = 30
    case oneHour = 60
    case twoHours = 120
    case fourHours = 240
    case eightHours = 480
    case twelveHours = 720

    var id: Int { rawValue }
    var title: String {
        switch self {
        case .fifteenMinutes: "15분"
        case .thirtyMinutes: "30분"
        case .oneHour: "1시간"
        case .twoHours: "2시간"
        case .fourHours: "4시간"
        case .eightHours: "8시간"
        case .twelveHours: "12시간"
        }
    }
}

struct AppNotification: Identifiable, Equatable {
    enum Kind { case success, warning, error }
    let id = UUID()
    let title: String
    let message: String
    let date = Date()
    let kind: Kind
    var isRead = false
}

@MainActor
final class AppModel: ObservableObject {
    static let shared = AppModel()
    var lastWidgetState: WidgetState?
    var lastWidgetReload = Date.distantPast
    var widgetFanRefreshPending = false
    @Published var selectedFeature: Feature = .overview
    @Published private(set) var disabledFeatures = storedDisabledFeatures()
    @Published var menuBarItems = MenuBarItem.load(from: .standard) {
        didSet { UserDefaults.standard.set(menuBarItems.map(\.rawValue), forKey: "MenuBarItems") }
    }
    @Published var menuBarWidths = UserDefaults.standard.dictionary(forKey: "MenuBarCardWidths") as? [String: Int] ?? [:] {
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
    @Published var volume = 42.0
    @Published var mute = false
    @Published var launchAtLogin = true
    @Published var menuBarOnly = UserDefaults.standard.object(forKey: "MenuBarOnly") as? Bool ?? true
    @Published var preventSleep = false
    @Published var preventSleepWithLidClosed = storedBool("PreventSleepWithLidClosed", default: false) {
        didSet {
            UserDefaults.standard.set(preventSleepWithLidClosed, forKey: "PreventSleepWithLidClosed")
            syncLidTimer()
        }
    }
    @Published private(set) var lidTimerMessage = ""
    private var lidTimerRequested = false
    private var lidTimerGeneration = 0
    private var lidTimerInFlight = false
    @Published var preventSleepUntil: Date?
    @Published var preventSleepStartedAt: Date?
    @Published var wifiEnabled = true
    @Published var refreshRate = 60
    @Published var resolution = "2560 × 1440"

    @Published var batteryLevel = 0
    var batteryPowerState: BatteryPowerState {
        BatteryPowerState(source: batteryState, charging: isBatteryCharging, current: batteryCurrentMilliAmps,
                          adapterCutConfirmed: batteryHelperResponsive && !batteryPolicyNeedsUpdate
                            && batteryHelperDiagnostic.contains("어댑터 차단 확인"))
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
    @Published private(set) var changingDisplayProfile = false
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
    @Published private(set) var trafficHistory: [TrafficSample] = []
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
    @Published var audioDeviceName = "출력 장치"
    @Published var audioDeviceID: AudioDeviceID = 0
    @Published var audioDevices: [AudioDeviceOption] = []
    @Published var systemMessage: String? {
        didSet {
            guard let message = systemMessage, !message.isEmpty else { return }
            recordNotification(message)
        }
    }
    @Published var notifications: [AppNotification] = []
    @Published var activeNotification: AppNotification?
    @Published var batteryHelperState: BatteryHelperState = .notInstalled
    @Published var batteryHelperResponsive = false
    @Published var batteryHelperControlAvailable = false
    @Published var batteryHelperDiagnostic = ""
    @Published var nativeChargeLimitAvailable = false
    @Published private(set) var batteryHelperRevision = 0
    // Revision 7 still supports every charge and discharge command.
    var batteryPolicyNeedsUpdate: Bool { batteryHelperState == .enabled && batteryHelperRevision < 7 }
    var lidTimerSupported: Bool { batteryHelperState == .enabled && batteryHelperRevision >= 8 }
    var batteryHelperUpdateAvailable: Bool { batteryHelperState == .enabled && !lidTimerSupported }
    @Published var batteryHelperUpdateInProgress = false
    @Published var batteryHelperUpdateStage = "관리자 승인 대기 중"
    @Published var batteryFeatureRequested = false
    @Published var batteryFeatureTransitioning = false
    @Published var batteryFeatureDisabling = false
    @Published private(set) var batteryLimitObservation = BatteryLimitObservation()
    @Published var batteryHistory: [BatterySample] = []
    @Published var fanHelperState: BatteryHelperState = .notInstalled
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
    @Published private(set) var fanPresetInFlight = false
    private var pendingFanPreset: (ratio: Double?, completion: (Bool) -> Void)?
    private var restoredFanControlAfterLaunch = false
    private(set) var fanSnapshotFailureCount = 0
    private var fanSnapshotInFlight = false
    private var fanMonitorRefreshTask: Task<Void, Never>?
    private var fanLifecycleGeneration = 0
    @Published private(set) var fanWritesInFlight = 0
    private var fanAppliedTargets: [Int: Double] = [:]
    private var fanHelperSessionID: String?
    private var removingFanHelper = false
    var fanControlsBusy: Bool { fanFeatureTransitioning || fanPresetInFlight || fanWritesInFlight > 0 || fanHelperUpdateInProgress }
    private var fanActivationAttempt = 0
    private var fanActivationProbeInFlight = false
    private var batteryActivationAttempt = 0
    private var batteryDeactivationAttempt = 0
    private var batteryDeactivationStartedAt: Date?
    private var hasPersistedFanControl: Bool { UserDefaults.standard.object(forKey: "FanManualModes") != nil }
    private var batteryPolicyApplyTask: Task<Void, Never>?
    private var gaugingCheckStarted: TimeInterval?
    private var systemGauging: BatteryGauging = .unknown
    private var dischargeCycle = DischargeCycle()
    private var dischargeRequested = false
    private var dischargeGeneration = 0
    private var preventSleepTask: Task<Void, Never>?
    private var speedTestTask: Task<Void, Never>?
    private var previousNetworkCounters: (received: UInt64, sent: UInt64, date: Date)?
    private var screenChangeObserver: NSObjectProtocol?
    var menuBarPresented = false {
        didSet {
            if menuBarPresented && !oldValue && visibleMenuBarItems.contains(.networkSpeed),
               let previousNetworkCounters, Date().timeIntervalSince(previousNetworkCounters.date) >= 5 {
                requestNetworkRefresh()
            }
        }
    }
    private var networkRefreshInFlight = false
    private var batteryProbeGeneration = 0
    private var pollTick = 0
    private var lastBatteryHistoryDate = Date.distantPast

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

    init() {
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
                if self?.dischargeRequested == true { self?.observeBatteryLimit(SystemServices.battery()) }
            }
        }
        Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.pollTick += 1
                self.syncLidTimer()
                let hasVisibleWindow = NSApplication.shared.windows.contains { $0.isVisible && $0.canBecomeKey }
                guard self.menuBarPresented || hasVisibleWindow || self.pollTick.isMultiple(of: 6) else {
                    if self.autoDischarge && self.batteryLimitObservation.target != nil {
                        self.observeBatteryLimit(SystemServices.battery())
                    }
                    return
                }
                self.refresh(refreshDisplays: false, periodic: true)
            }
        }
    }

    func refresh(refreshDisplays: Bool = true, periodic: Bool = false) {
        defer { publishWidgetState() }
        let needsPolicySync = batteryHelperState != .enabled || batteryPolicyNeedsUpdate
        if MacHardware.current.hasInternalBattery {
            let battery = SystemServices.battery()
            if batteryLevel != battery.level { batteryLevel = battery.level }
            if batteryState != battery.state { batteryState = battery.state }
            if cycleCount != battery.cycleCount { cycleCount = battery.cycleCount }
            if batteryHealth != battery.healthPercent { batteryHealth = battery.healthPercent }
            if batteryTemperature != battery.temperature { batteryTemperature = battery.temperature }
            if isBatteryCharging != battery.isCharging { isBatteryCharging = battery.isCharging }
            if batteryCurrentMilliAmps != battery.currentMilliAmps { batteryCurrentMilliAmps = battery.currentMilliAmps }
            observeBatteryLimit(battery)
            let lastSample = batteryHistory.last
            let temperatureChanged = abs((lastSample?.temperature ?? -100) - (battery.temperature ?? -100)) >= 0.1
            if battery.state != "알 수 없음",
               lastSample?.level != battery.level || temperatureChanged || Date().timeIntervalSince(lastBatteryHistoryDate) >= 60 {
                batteryHistory.append(BatterySample(date: .now, level: battery.level, temperature: battery.temperature))
                lastBatteryHistoryDate = .now
                if batteryHistory.count > 60 { batteryHistory.removeFirst(batteryHistory.count - 60) }
            }
        }

        if refreshDisplays { reloadDisplays() }

        if !periodic || selectedFeature == .overview || selectedFeature == .audio
            || (menuBarPresented && visibleMenuBarItems.contains(.volume)) {
            let audio = SystemServices.audio()
            if volume != audio.volume { volume = audio.volume }
            if mute != audio.muted { mute = audio.muted }
            if audioDeviceName != audio.deviceName { audioDeviceName = audio.deviceName }
            if audioDeviceID != audio.deviceID { audioDeviceID = audio.deviceID }
            if audioDevices != audio.devices { audioDevices = audio.devices }
        }

        if !periodic || selectedFeature == .overview || selectedFeature == .network
            || (menuBarPresented && visibleMenuBarItems.contains(.networkSpeed)) {
            requestNetworkRefresh()
        }
        if !periodic || pollTick.isMultiple(of: 6) {
            let launchAtLogin = SystemServices.launchesAtLogin
            if self.launchAtLogin != launchAtLogin { self.launchAtLogin = launchAtLogin }
            if MacHardware.current.hasInternalBattery, HelperTrust.team != nil, ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27 {
                let nativeChargeLimitAvailable = BMCPowerUIChargeClient.isSupported()
                if self.nativeChargeLimitAvailable != nativeChargeLimitAvailable { self.nativeChargeLimitAvailable = nativeChargeLimitAvailable }
            } else { nativeChargeLimitAvailable = false }
            if !batteryHelperUpdateInProgress {
                let state = BatteryHelperClient.shared.state
                if batteryHelperState != state { batteryHelperState = state }
                let revision = BatteryHelperClient.shared.revision
                if batteryHelperRevision != revision {
                    batteryHelperRevision = revision
                    syncLidTimer()
                }
                probeBatteryHelper(synchronizeOnSuccess: needsPolicySync)
            }
            if !fanHelperUpdateInProgress && !removingFanHelper {
                let state = FanHelperClient.shared.state
                if fanHelperState != state { fanHelperState = state; fanHelperResponsive = false }
                let update = FanHelperClient.shared.updateAvailable
                if fanHelperUpdateAvailable != update {
                    fanHelperUpdateAvailable = update
                    if update {
                        fanHelperResponsive = false
                        fans = []
                        thermalSensors = []
                        fanFeatureTransitioning = false
                    }
                }
            }
        }
        if periodic, selectedFeature == .battery, !pollTick.isMultiple(of: 6) { probeBatteryHelper() }
        if !periodic || pollTick.isMultiple(of: 6) || selectedFeature == .overview || selectedFeature == .turbine || fanCurveEnabled
            || (menuBarPresented && visibleMenuBarItems.contains(.turbine)) {
            refreshThermals()
        }
    }

    private func requestNetworkRefresh() {
        guard !networkRefreshInFlight else { return }
        networkRefreshInFlight = true
        Task { [weak self] in
            let snapshot = await Task.detached(priority: .utility) { SystemServices.network() }.value
            self?.receiveNetwork(snapshot)
        }
    }

    private func receiveNetwork(_ network: NetworkSnapshot) {
        networkRefreshInFlight = false
        if wifiEnabled != network.isPowered { wifiEnabled = network.isPowered }
        if networkName != network.name { networkName = network.name }
        if ipAddress != network.ipAddress { ipAddress = network.ipAddress }
        if wifiRate != network.wifiRate { wifiRate = network.wifiRate }
        if wifiRSSI != network.wifiRSSI { wifiRSSI = network.wifiRSSI }
        if ethernetName != network.ethernetName { ethernetName = network.ethernetName }
        if ethernetConnected != network.ethernetConnected { ethernetConnected = network.ethernetConnected }
        if ethernetSpeed != network.ethernetSpeed { ethernetSpeed = network.ethernetSpeed }
        let now = Date()
        // Never label a counter reset or a long gap between polls as current traffic.
        if let previous = previousNetworkCounters,
           (0.001...35).contains(now.timeIntervalSince(previous.date)),
           network.receivedBytes >= previous.received, network.sentBytes >= previous.sent {
            let seconds = now.timeIntervalSince(previous.date)
            let sample = TrafficSample(
                time: now,
                received: Double(network.receivedBytes - previous.received) * 8 / seconds / 1_000_000,
                sent: Double(network.sentBytes - previous.sent) * 8 / seconds / 1_000_000
            )
            trafficHistory = Array(trafficHistory.suffix(35)) + [sample]
        } else if !trafficHistory.isEmpty {
            trafficHistory = []
        }
        previousNetworkCounters = (network.receivedBytes, network.sentBytes, now)
    }

    private func probeBatteryHelper(synchronizeOnSuccess: Bool = false) {
        guard MacHardware.current.hasInternalBattery, HelperTrust.team != nil, !batteryHelperUpdateInProgress else { return }
        batteryProbeGeneration += 1
        let generation = batteryProbeGeneration
        guard batteryHelperState == .enabled else {
            batteryHelperResponsive = false
            batteryHelperControlAvailable = false
            return
        }
        BatteryHelperClient.shared.probe { [weak self] responsive, controlAvailable, message in
            Task { @MainActor in
                guard let self, self.batteryProbeGeneration == generation, !self.batteryHelperUpdateInProgress else { return }
                if self.batteryHelperResponsive != responsive { self.batteryHelperResponsive = responsive }
                if self.batteryHelperControlAvailable != controlAvailable { self.batteryHelperControlAvailable = controlAvailable }
                if self.batteryHelperDiagnostic != message { self.batteryHelperDiagnostic = message }
                if controlAvailable && synchronizeOnSuccess && !self.batteryPolicyNeedsUpdate { self.synchronizeBatteryPolicy() }
            }
        }
    }

    func installFanHelper() {
        performFanHelperInstall(isUpdate: false)
    }

    func reinstallFanHelper() {
        performFanHelperInstall(isUpdate: true)
    }

    private func performFanHelperInstall(isUpdate: Bool) {
        guard !unsupportedFeatures.contains(.turbine), !fanControlsBusy else { return }
        fanLifecycleGeneration += 1
        fanHelperUpdateInProgress = true
        if fanHelperState == .enabled, fanFeatureRequested, fanManualModes.values.contains(true) || fanCurveEnabled {
            fanHelperUpdateStage = "팬 자동 제어 복구 중"
            FanHelperClient.shared.restore { [weak self] success, message in
                Task { @MainActor in
                    guard let self else { return }
                    guard success else {
                        self.fanHelperUpdateInProgress = false
                        self.systemMessage = "팬 자동 제어 복구 실패 · 기존 헬퍼 유지: \(message)"
                        return
                    }
                    try? await Task.sleep(for: .seconds(3))
                    self.installPreparedFanHelper(isUpdate: isUpdate)
                }
            }
        } else {
            installPreparedFanHelper(isUpdate: isUpdate)
        }
    }

    private func installPreparedFanHelper(isUpdate: Bool) {
        fanHelperUpdateStage = "관리자 승인 대기 중"
        fanAppliedTargets.removeAll()
        restoredFanControlAfterLaunch = false
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try FanHelperClient.shared.install() }
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success:
                    self.fanHelperUpdateStage = "팬 연결 확인 중"
                    self.fanHelperState = FanHelperClient.shared.state
                    self.fanHelperUpdateAvailable = FanHelperClient.shared.updateAvailable
                    self.fanHelperResponsive = false
                    guard !self.fanHelperUpdateAvailable else {
                        self.fanHelperUpdateInProgress = false
                        self.systemMessage = "설치된 팬 헬퍼 버전을 확인하지 못해 센서 조회를 중단했습니다."
                        return
                    }
                    FanHelperClient.shared.snapshot { [weak self] snapshotResult in
                        DispatchQueue.main.async {
                            guard let self else { return }
                            self.fanHelperUpdateInProgress = false
                            if case .success(let snapshot) = snapshotResult {
                                self.fanHelperResponsive = true
                                if self.fans != snapshot.fans { self.fans = snapshot.fans }
                                if self.thermalSensors != snapshot.sensors { self.thermalSensors = snapshot.sensors }
                                if snapshot.fans.isEmpty {
                                    self.fanDiagnostic = snapshot.fanDiagnostic
                                    self.systemMessage = "팬 헬퍼 설치됨 · 팬 센서 응답을 기다리고 있습니다."
                                } else {
                                    self.refreshThermals()
                                    self.systemMessage = "Fan Helper \(isUpdate ? "업데이트" : "설치") 완료"
                                }
                            } else {
                                self.systemMessage = "Fan Helper 설치됨 · 팬 연결을 확인하세요."
                            }
                        }
                    }
                case .failure(let error):
                    self.fanHelperUpdateInProgress = false
                    self.resumeAfterFanMaintenance(error, action: "팬 헬퍼 설치")
                }
            }
        }
    }

    private func resumeAfterFanMaintenance(_ error: Error, action: String) {
        let reason = Self.maintenanceError(error, action: action)
        systemMessage = reason
        guard fanFeatureRequested, fanHelperState == .enabled else { return }
        fanAppliedTargets.removeAll()
        if fanHelperUpdateAvailable && (fanManualModes.values.contains(true) || fanCurveEnabled) && !fans.isEmpty {
            fanFeatureTransitioning = true
            restoreSavedFanSettings { [weak self] ok, detail in
                Task { @MainActor in
                    guard let self else { return }
                    self.fanFeatureTransitioning = false
                    self.systemMessage = ok ? reason + " · 기존 팬 설정 재적용됨" : reason + " · 팬 설정 복구 실패: " + detail
                    self.refreshThermals()
                }
            }
        } else {
            restoredFanControlAfterLaunch = false
            refreshThermals()
        }
    }

    func uninstallFanHelper() {
        guard !fanFeatureTransitioning, !fanHelperUpdateInProgress else { return }
        removingFanHelper = true
        beginFanFeatureDeactivation()
    }

    func refreshThermals() {
        // Older helpers leak an IOHID connection on each snapshot.
        guard HelperTrust.team != nil, !fanHelperUpdateAvailable, fanFeatureRequested, !fanFeatureDisabling,
              !fanHelperUpdateInProgress, fanHelperState == .enabled,
              !fanSnapshotInFlight else { return }
        fanSnapshotInFlight = true
        let generation = fanLifecycleGeneration
        FanHelperClient.shared.snapshot { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                self.fanSnapshotInFlight = false
                defer {
                    self.publishWidgetState(force: self.widgetFanRefreshPending)
                    self.widgetFanRefreshPending = false
                }
                guard generation == self.fanLifecycleGeneration,
                      self.fanFeatureRequested, !self.fanFeatureDisabling else { return }
                switch result {
                case .success(let snapshot):
                    if snapshot.helperSessionID != self.fanHelperSessionID {
                        self.fanHelperSessionID = snapshot.helperSessionID
                        self.fanAppliedTargets.removeAll()
                        self.restoredFanControlAfterLaunch = false
                    }
                    self.fanSnapshotFailureCount = 0
                    if !self.fanHelperResponsive { self.fanHelperResponsive = true }
                    let sensors = snapshot.sensors.sorted {
                        let nameOrder = $0.name.localizedStandardCompare($1.name)
                        return nameOrder == .orderedSame ? $0.id < $1.id : nameOrder == .orderedAscending
                    }
                    if self.thermalSensors != sensors { self.thermalSensors = sensors }
                    if self.fans != snapshot.fans { self.fans = snapshot.fans }
                    if self.fanDiagnostic != snapshot.fanDiagnostic { self.fanDiagnostic = snapshot.fanDiagnostic }
                    for fan in snapshot.fans where self.fanTargets[fan.id] == nil { self.fanTargets[fan.id] = Double(fan.currentRPM) }
                    if self.fanFeatureTransitioning {
                        if !self.fanFeatureDisabling { self.verifyFanControlReady() }
                        return
                    }
                    // A missing sensor can be transient. Never persist OFF or restore on a read-only snapshot.
                    guard !self.fanHelperUpdateAvailable, self.fans.contains(where: \.controllable) else { return }
                    if !self.restoredFanControlAfterLaunch, self.hasPersistedFanControl {
                        self.restoredFanControlAfterLaunch = true
                        Task { @MainActor [weak self] in
                            try? await Task.sleep(for: .milliseconds(700))
                            guard let self, generation == self.fanLifecycleGeneration,
                                  self.fanFeatureRequested, !self.fanFeatureTransitioning, self.fans.contains(where: \.controllable) else { return }
                            if self.fanCurveEnabled {
                                self.applyFanCurveIfNeeded()
                            } else {
                                let savedTargets = Dictionary(uniqueKeysWithValues: self.fans.compactMap { fan in
                                    fan.controllable && self.fanManualModes[fan.id] == true ? self.fanTargets[fan.id].map { (fan.id, Int($0)) } : nil
                                })
                                if savedTargets.isEmpty { self.setAllFansAutomatic() }
                                else { self.applyFanTargets(savedTargets) { _ in } }
                            }
                        }
                    } else {
                        self.applyFanCurveIfNeeded()
                    }
                case .failure(let error):
                    self.fanAppliedTargets.removeAll()
                    self.fanHelperResponsive = false
                    self.fanSnapshotFailureCount += 1
                    if self.fanSnapshotFailureCount < 3 {
                        let retryDelay = 500 * self.fanSnapshotFailureCount
                        Task { @MainActor [weak self] in
                            try? await Task.sleep(for: .milliseconds(retryDelay))
                            self?.refreshThermals()
                        }
                    } else {
                        self.fanFeatureTransitioning = false
                        self.systemMessage = "터빈 센서 읽기 실패: \(error.localizedDescription)"
                    }
                }
            }
        }
    }

    private func verifyFanControlReady() {
        guard !fanActivationProbeInFlight else { return }
        guard !fanHelperUpdateAvailable else {
            fanFeatureTransitioning = false
            systemMessage = "저장된 팬 제어를 적용하려면 팬 헬퍼를 업데이트하세요."
            return
        }
        if !fans.isEmpty, !fans.contains(where: \.controllable) {
            fanFeatureTransitioning = false
            systemMessage = "이 Mac에서는 팬 속도만 확인할 수 있습니다."
            return
        }
        guard fans.contains(where: { $0.controllable && $0.maximumRPM > $0.minimumRPM }) else {
            if fanActivationAttempt < 12 {
                fanActivationAttempt += 1
                Task { @MainActor [weak self] in
                    try? await Task.sleep(for: .milliseconds(750))
                    self?.refreshThermals()
                }
            } else {
                fanActivationAttempt = 0
                fanFeatureTransitioning = false
                systemMessage = "팬 모니터 준비 시간이 초과되었습니다. 터빈을 다시 켜 주세요."
            }
            return
        }
        fanActivationProbeInFlight = true
        restoreSavedFanSettings { [weak self] success, message in
            Task { @MainActor in
                guard let self, self.fanFeatureTransitioning else { return }
                self.fanActivationProbeInFlight = false
                if success {
                    self.fanActivationAttempt = 0
                    self.restoredFanControlAfterLaunch = true
                    self.fanFeatureTransitioning = false
                    self.refreshThermals()
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(for: .seconds(1))
                        self?.refreshThermals()
                        try? await Task.sleep(for: .seconds(2))
                        self?.refreshThermals()
                    }
                } else if self.fanActivationAttempt < 1 {
                    self.fanActivationAttempt += 1
                    try? await Task.sleep(for: .milliseconds(750))
                    self.refreshThermals()
                } else {
                    self.fanActivationAttempt = 0
                    self.fanFeatureTransitioning = false
                    self.systemMessage = "팬 제어 준비 실패: \(message)"
                }
            }
        }
    }

    private func restoreSavedFanSettings(completion: @escaping (Bool, String) -> Void) {
        guard fans.contains(where: \.controllable) else {
            completion(false, "제어 가능한 팬이 감지되지 않았습니다.")
            return
        }
        if fans.allSatisfy({ fanManualModes[$0.id] != true }), !fanCurveEnabled {
            FanHelperClient.shared.restore(completion: completion)
            return
        }
        let targets = fans.filter(\.controllable).map { fan in
            FanControlRequest(index: fan.id, automatic: fanManualModes[fan.id] != true,
                              targetRPM: Int(fanTargets[fan.id] ?? Double(fan.minimumRPM)))
        }
        FanHelperClient.shared.apply(targets, completion: completion)
    }

    func setFanAutomatic(_ fan: FanReading) {
        guard fanFeatureRequested, !fanFeatureTransitioning, !fanPresetInFlight,
              fanWritesInFlight == 0, !fanHelperUpdateInProgress, !fanHelperUpdateAvailable, fan.controllable else { return }
        fanWritesInFlight += 1
        FanHelperClient.shared.setFan(index: fan.id, automatic: true, targetRPM: fan.currentRPM) { [weak self] success, message in
            Task { @MainActor in
                self?.fanWritesInFlight -= 1
                if success {
                    self?.fanManualModes[fan.id] = false
                    self?.fanAppliedTargets.removeValue(forKey: fan.id)
                    self?.refreshThermals()
                }
                else { self?.fanAppliedTargets.removeAll(); self?.systemMessage = message }
            }
        }
    }

    func setFanTarget(_ fan: FanReading, rpm: Double) {
        guard fanFeatureRequested, !fanFeatureTransitioning, !fanPresetInFlight,
              fanWritesInFlight == 0, !fanHelperUpdateInProgress, !fanHelperUpdateAvailable, fan.controllable else { return }
        fanWritesInFlight += 1
        let safeRPM = Int(min(max(rpm, Double(fan.minimumRPM)), Double(fan.maximumRPM)))
        fanTargets[fan.id] = Double(safeRPM)
        FanHelperClient.shared.setFan(index: fan.id, automatic: false, targetRPM: safeRPM) { [weak self] success, message in
            Task { @MainActor in
                self?.fanWritesInFlight -= 1
                if success {
                    self?.fanManualModes[fan.id] = true
                    self?.fanAppliedTargets[fan.id] = Double(safeRPM)
                    self?.refreshThermals()
                } else { self?.fanAppliedTargets.removeAll() }
                self?.systemMessage = success ? "\(fan.name) \(safeRPM) RPM 적용" : message
            }
        }
    }

    func setAllFansAutomatic() {
        applyFanPreset(ratio: nil) { _ in }
    }

    func setAllFans(ratio: Double) {
        applyFanPreset(ratio: ratio) { _ in }
    }

    func applyFanTargets(_ targets: [Int: Int], completion: @escaping (Bool) -> Void) {
        guard fanFeatureRequested, !fanFeatureTransitioning, !fanPresetInFlight, fanWritesInFlight == 0,
              !fanHelperUpdateInProgress, !fanHelperUpdateAvailable else { completion(false); return }
        let targetFans = fans.filter { $0.controllable && targets[$0.id] != nil }
        guard !targetFans.isEmpty else { completion(false); return }
        let requests = targetFans.map { fan in
            let requested = targets[fan.id] ?? fan.currentRPM
            let rpm = min(max(requested, fan.minimumRPM), fan.maximumRPM)
            return FanControlRequest(index: fan.id, automatic: false, targetRPM: rpm)
        }
        sendFanBatch(requests, completion: completion)
    }

    func applyFanPreset(ratio: Double?, completion: @escaping (Bool) -> Void) {
        guard fanFeatureRequested, !fanFeatureTransitioning, fanWritesInFlight == 0,
              !fanHelperUpdateInProgress, !fanHelperUpdateAvailable else { completion(false); return }
        if fanPresetInFlight {
            pendingFanPreset?.completion(false)
            pendingFanPreset = (ratio, completion)
            return
        }
        startFanPreset(ratio: ratio, completion: completion)
    }

    private func startFanPreset(ratio: Double?, completion: @escaping (Bool) -> Void) {
        let targets = fans.filter(\.controllable)
        guard !targets.isEmpty else { completion(false); return }
        fanPresetInFlight = true
        if ratio == nil {
            FanHelperClient.shared.restore { [weak self] success, message in
                Task { @MainActor in
                    guard let self else { completion(false); return }
                    if success {
                        for fan in targets { self.fanManualModes[fan.id] = false }
                    }
                    self.fanAppliedTargets.removeAll()
                    self.recordNotification(message, kind: success ? .success : .error)
                    self.fanPresetInFlight = false
                    completion(success)
                    if let pending = self.pendingFanPreset {
                        self.pendingFanPreset = nil
                        self.startFanPreset(ratio: pending.ratio, completion: pending.completion)
                    } else { self.refreshThermals() }
                }
            }
            return
        }
        let safeRatio = min(max(ratio ?? 0, 0), 1)
        let requests = targets.map { fan in
            FanControlRequest(index: fan.id, automatic: false,
                              targetRPM: Int((Double(fan.minimumRPM) + safeRatio * Double(fan.maximumRPM - fan.minimumRPM)).rounded()))
        }
        sendFanBatch(requests, completion: completion)
    }

    private func sendFanBatch(_ requests: [FanControlRequest], completion: @escaping (Bool) -> Void) {
        fanPresetInFlight = true
        refreshFanMonitorBurst(seconds: 35)
        FanHelperClient.shared.apply(requests) { [weak self] success, message in
            Task { @MainActor in
                guard let self else { completion(false); return }
                if success {
                    for request in requests {
                        self.fanManualModes[request.index] = !request.automatic
                        self.fanTargets[request.index] = Double(request.targetRPM)
                        self.fanAppliedTargets[request.index] = request.automatic ? nil : Double(request.targetRPM)
                    }
                } else { self.fanAppliedTargets.removeAll() }
                self.recordNotification(message, kind: success ? .success : .error)
                self.fanPresetInFlight = false
                self.refreshFanMonitorBurst(seconds: 8)
                completion(success)
                if let pending = self.pendingFanPreset {
                    self.pendingFanPreset = nil
                    self.startFanPreset(ratio: pending.ratio, completion: pending.completion)
                } else { self.refreshThermals() }
            }
        }
    }

    private func refreshFanMonitorBurst(seconds: Int) {
        fanMonitorRefreshTask?.cancel()
        let generation = fanLifecycleGeneration
        fanMonitorRefreshTask = Task { @MainActor [weak self] in
            for _ in 0..<seconds {
                guard !Task.isCancelled, let self, self.fanFeatureRequested,
                      !self.fanFeatureDisabling, generation == self.fanLifecycleGeneration else { return }
                self.refreshThermals()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func applyFanCurveIfNeeded() {
        guard fanFeatureRequested, !fanFeatureTransitioning, !fanPresetInFlight, fanCurveEnabled,
              let hottest = thermalSensors.map(\.value).max(), fanCurveHigh > fanCurveLow else { return }
        let ratio = min(max((hottest - fanCurveLow) / (fanCurveHigh - fanCurveLow), 0), 1)
        var targets: [Int: Int] = [:]
        for fan in fans where fan.controllable {
            let target = Double(fan.minimumRPM) + ratio * Double(fan.maximumRPM - fan.minimumRPM)
            if fanAppliedTargets[fan.id] == nil || abs((fanAppliedTargets[fan.id] ?? 0) - target) >= 50 {
                targets[fan.id] = Int(target)
            }
        }
        if !targets.isEmpty { applyFanTargets(targets) { _ in } }
    }

    private func synchronizeBatteryPolicy() {
        guard isFeatureEnabled(.battery), !batteryFeatureDisabling else { return }
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "BatterySettingsSaved") else {
            scheduleBatteryPolicyApply(reportResult: false)
            return
        }
        BatteryHelperClient.shared.currentPolicy { [weak self] enabled, upper, lower, temperature, autoDischarge, calibration in
            Task { @MainActor in
                guard let self else { return }
                self.chargeLimit = Double(upper)
                self.batteryProtection = enabled
                self.thermalLimit = min(max(temperature, 35), 45)
                self.thermalProtection = temperature > 0
                self.sailingRange = Double(max(5, min(20, upper - lower)))
                self.sailingMode = upper - lower > 5
                self.autoDischarge = autoDischarge
                self.calibrationMode = calibration
                defaults.set(true, forKey: "BatterySettingsSaved")
                self.saveBatterySettings()
                self.scheduleBatteryPolicyApply(reportResult: false)
            }
        } onError: { [weak self] error in
            Task { @MainActor in self?.systemMessage = "저장된 배터리 정책을 불러오지 못했습니다: \(error.localizedDescription)" }
        }
    }

    func setVolume(_ value: Double) {
        volume = value
        perform { try SystemServices.setVolume(value) }
    }

    func setMuted(_ value: Bool) {
        mute = value
        perform { try SystemServices.setMuted(value) }
    }

    func setOutputDevice(_ device: AudioDeviceID) {
        audioDeviceID = device
        perform { try SystemServices.setOutputDevice(device) }
        refresh()
    }

    func changeDisplayProfile(_ display: DisplaySnapshot, size: DisplaySize, action: NativeDisplayModel.Action) {
        guard !changingDisplayProfile, displayPreview == nil, displayFeatureEnabled,
              let identity = display.identity, identity.connected,
              CGDisplayIsBuiltin(identity.id) == 0, CGDisplayRotation(identity.id) == 0,
              CGDisplayIsInMirrorSet(identity.id) == 0, let device = display.nativeModel,
              device == NativeDisplayModel(vendor: identity.vendor, product: identity.model),
              let script = device.maintenanceScript(action, size: size) else {
            systemMessage = "화면 연결이 바뀌었습니다. 디스플레이를 다시 확인하세요."
            return
        }
        let available = DisplayModes.available(identity.id)
        if action == .install {
            guard let panel = DisplayModes.panelSize(in: available), size.fits(panel),
                  !available.contains(where: { DisplayModeOption($0).matchesHiDPI(size) }),
                  device.registration() == .absent else {
                systemMessage = "현재 패널 크기와 등록된 모드를 다시 확인하세요."
                reloadDisplays()
                return
            }
        } else if device.registration() != .managed(size) {
            systemMessage = "설정 파일이 변경되어 제거할 수 없습니다."
            reloadDisplays()
            return
        }
        changingDisplayProfile = true
        Task { @MainActor [weak self] in
            let result = await Task.detached(priority: .userInitiated) {
                Result { try AdministratorCommand.run(["/bin/sh", "-c", script, "bettermac-hidpi"]) }
            }.value
            guard let self else { return }
            self.changingDisplayProfile = false
            self.reloadDisplays()
            switch result {
            case .success:
                let expected: NativeDisplayModel.Registration = action == .install ? .managed(size) : .absent
                guard device.registration() == expected else {
                    self.systemMessage = "네이티브 HiDPI 설정 파일을 확인할 수 없습니다."
                    return
                }
                let message = action == .install ? "모드를 등록했습니다. 모니터 재연결 후 지원 목록을 확인하세요." :
                    "등록 파일을 제거했습니다. 모니터 재연결 또는 Mac 재시동 후 반영됩니다."
                self.recordNotification(message, kind: .success)
            case .failure(let error):
                if (error as? CocoaError)?.code != .userCancelled {
                    self.systemMessage = error.localizedDescription
                }
            }
        }
    }

    func setDisplayBrightness(displayID: CGDirectDisplayID, percent: Double) {
        if displayID == self.displayID { brightness = percent }
        do {
            let method = try SystemServices.setDisplayBrightness(displayID: displayID, percent: percent)
            if let index = displays.firstIndex(where: { $0.displayID == displayID }) {
                displays[index].brightness = percent
                displays[index].brightnessMethod = method
            }
            systemMessage = nil
        } catch {
            systemMessage = error.localizedDescription
        }
    }

    func selectDisplay(_ id: CGDirectDisplayID) {
        let display = displays.first { $0.id == id }
            ?? displays.first { CGDisplayIsMain($0.id) != 0 } ?? displays.first ?? DisplaySnapshot()
        displayID = display.displayID
        displayName = display.name
        resolution = display.resolution
        refreshRate = display.refreshRate
        hdrCapable = display.hdrCapable
        if let displayBrightness = display.brightness { brightness = displayBrightness }
    }

    func setDisplayFeatureEnabled(_ enabled: Bool) {
        setFeatureEnabled(.display, enabled: enabled)
    }

    func isFeatureEnabled(_ feature: Feature) -> Bool {
        !feature.canDisable || !hiddenFeatures.contains(feature)
    }

    func setFeatureEnabled(_ feature: Feature, enabled: Bool) {
        defer { publishWidgetState() }
        guard feature.canDisable, !(feature == .battery && batteryHelperUpdateInProgress) else { return }
        guard !unsupportedFeatures.contains(feature) else { return }
        if feature == .turbine {
            guard !fanControlsBusy else { return }
            if enabled { beginFanFeatureActivation() }
            else if fanHelperState == .enabled { beginFanFeatureDeactivation() }
            else { finishFanDeactivation() }
            return
        }
        if feature == .battery {
            if enabled { beginBatteryFeatureActivation() }
            else { beginBatteryFeatureDeactivation() }
            return
        }
        if enabled { disabledFeatures.remove(feature) }
        else { disabledFeatures.insert(feature) }
        UserDefaults.standard.set(disabledFeatures.map(\.rawValue), forKey: "DisabledFeatures")
        if !enabled {
            switch feature {
            case .display:
                restoreDisplay()
                SystemServices.restoreSoftwareDisplayDimming()
            case .caffeine: stopPreventSleep()
            default: break
            }
        }
    }

    private func beginBatteryFeatureDeactivation() {
        guard !batteryFeatureTransitioning else { return }
        renewDischarge(active: false)
        batteryLimitObservation.begin(target: nil, now: ProcessInfo.processInfo.systemUptime)
        batteryPolicyApplyTask?.cancel()
        batteryFeatureTransitioning = true
        batteryFeatureDisabling = true
        batteryDeactivationAttempt = 0
        batteryDeactivationStartedAt = .now
        let nativeSuccess = !nativeChargeLimitAvailable || BMCPowerUIChargeClient.applyLimit(100)
        guard batteryHelperState == .enabled else {
            finishBatteryFeatureDeactivation(nativeSuccess: nativeSuccess, helperSuccess: true, message: "")
            return
        }
        BatteryHelperClient.shared.restore { [weak self] helperSuccess, message in
            Task { @MainActor in
                self?.finishBatteryFeatureDeactivation(nativeSuccess: nativeSuccess, helperSuccess: helperSuccess, message: message)
            }
        }
    }

    private func beginBatteryFeatureActivation() {
        guard !batteryFeatureTransitioning else { return }
        batteryFeatureTransitioning = true
        batteryFeatureDisabling = false
        batteryActivationAttempt = 0
        disabledFeatures.remove(.battery)
        UserDefaults.standard.set(disabledFeatures.map(\.rawValue), forKey: "DisabledFeatures")
        batteryFeatureRequested = true
        // With no helper, only the read-only battery dashboard can be enabled.
        guard batteryHelperState == .enabled else {
            batteryFeatureTransitioning = false
            return
        }
        if batteryPolicyNeedsUpdate {
            performBatteryHelperInstall(isUpdate: true) { [weak self] success, message in
                Task { @MainActor in
                    guard let self, self.batteryFeatureTransitioning else { return }
                    if success {
                        self.attemptBatteryFeatureActivation()
                    } else {
                        self.finishFailedBatteryFeatureActivation(message: message)
                    }
                }
            }
            return
        }
        attemptBatteryFeatureActivation()
    }

    private func finishFailedBatteryFeatureActivation(message: String) {
        disabledFeatures.insert(.battery)
        UserDefaults.standard.set(disabledFeatures.map(\.rawValue), forKey: "DisabledFeatures")
        batteryFeatureRequested = false
        batteryActivationAttempt = 0
        batteryFeatureTransitioning = false
        batteryFeatureDisabling = false
        systemMessage = "충전 관리 준비 실패 · 볼트 기능을 켜지 못했습니다: \(message)"
    }

    private func attemptBatteryFeatureActivation() {
        guard batteryFeatureTransitioning else { return }
        applyBatteryPolicy(reportResult: false) { [weak self] success, message in
            Task { @MainActor in
                guard let self, self.batteryFeatureTransitioning else { return }
                if success {
                    // The XPC reply acknowledges settings, not hardware enforcement.
                    // Bound the blocking phase; retain an inline pending/delayed state afterwards.
                    for _ in 0..<15 {
                        self.observeBatteryLimit(SystemServices.battery())
                        if self.batteryLimitObservation.state != .waiting { break }
                        try? await Task.sleep(for: .seconds(2))
                        guard self.batteryFeatureTransitioning, !self.batteryFeatureDisabling else { return }
                    }
                    self.refresh(refreshDisplays: false)
                    self.batteryActivationAttempt = 0
                    self.batteryFeatureTransitioning = false
                } else if self.batteryActivationAttempt < 5 {
                    self.batteryActivationAttempt += 1
                    try? await Task.sleep(for: .milliseconds(750))
                    self.attemptBatteryFeatureActivation()
                } else {
                    self.finishFailedBatteryFeatureActivation(message: message)
                }
            }
        }
    }

    private func finishBatteryFeatureDeactivation(nativeSuccess: Bool, helperSuccess: Bool, message: String) {
        guard batteryFeatureTransitioning else { return }
        guard nativeSuccess, helperSuccess else {
            batteryFeatureTransitioning = false
            batteryFeatureDisabling = false
            batteryDeactivationStartedAt = nil
            systemMessage = "충전 기본 상태 복구 실패 · 볼트 기능을 유지합니다: \(message)"
            return
        }
        guard nativeChargeLimitAvailable else {
            completeBatteryFeatureDeactivation()
            return
        }
        verifyBatteryFeatureDeactivation()
    }

    private func verifyBatteryFeatureDeactivation() {
        guard batteryFeatureTransitioning else { return }
        var error: NSError?
        let currentLimit = BMCPowerUIChargeClient.currentLimitWithError(&error)
        let restoreSettled = batteryDeactivationStartedAt.map { Date().timeIntervalSince($0) >= 12 } ?? false
        if error == nil, currentLimit == 100, restoreSettled {
            completeBatteryFeatureDeactivation()
            return
        }
        guard batteryDeactivationAttempt < 40 else {
            batteryFeatureTransitioning = false
            batteryFeatureDisabling = false
            batteryDeactivationAttempt = 0
            batteryDeactivationStartedAt = nil
            let detail = error?.localizedDescription ?? "현재 제한 \(currentLimit)%"
            systemMessage = "충전 기본 상태 복구 확인 실패 · 볼트 기능을 유지합니다: \(detail)"
            return
        }
        batteryDeactivationAttempt += 1
        if batteryDeactivationAttempt.isMultiple(of: 4) {
            _ = BMCPowerUIChargeClient.applyLimit(100)
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(500))
            self?.verifyBatteryFeatureDeactivation()
        }
    }

    private func completeBatteryFeatureDeactivation() {
        guard batteryFeatureTransitioning else { return }
        batteryDeactivationAttempt = 0
        batteryDeactivationStartedAt = nil
        batteryFeatureTransitioning = false
        batteryFeatureDisabling = false
        disabledFeatures.insert(.battery)
        UserDefaults.standard.set(disabledFeatures.map(\.rawValue), forKey: "DisabledFeatures")
        batteryFeatureRequested = false
    }

    private func beginFanFeatureActivation() {
        guard !fanFeatureTransitioning, !fanHelperUpdateInProgress else { return }
        fanAppliedTargets.removeAll()
        fanLifecycleGeneration += 1
        fanSnapshotFailureCount = 0
        disabledFeatures.remove(.turbine)
        UserDefaults.standard.set(disabledFeatures.map(\.rawValue), forKey: "DisabledFeatures")
        fanFeatureRequested = true
        fanFeatureDisabling = false
        fanActivationAttempt = 0
        fanActivationProbeInFlight = false
        fanFeatureTransitioning = fanHelperState == .enabled && !fanHelperUpdateAvailable
        if fanFeatureTransitioning { refreshThermals() }
    }

    private func beginFanFeatureDeactivation() {
        guard !fanFeatureTransitioning, !fanHelperUpdateInProgress else { return }
        fanLifecycleGeneration += 1
        pendingFanPreset?.completion(false)
        pendingFanPreset = nil
        fanFeatureTransitioning = true
        fanFeatureDisabling = true
        fanActivationAttempt = 0
        attemptFanFeatureDeactivation()
    }

    private func finishFanDeactivation() {
        disabledFeatures.insert(.turbine)
        UserDefaults.standard.set(disabledFeatures.map(\.rawValue), forKey: "DisabledFeatures")
        fanFeatureRequested = false
    }

    private func attemptFanFeatureDeactivation() {
        guard fanFeatureTransitioning, fanFeatureDisabling else { return }
        if fanPresetInFlight || fanWritesInFlight > 0 || fanSnapshotInFlight {
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .milliseconds(300))
                self?.attemptFanFeatureDeactivation()
            }
            return
        }
        FanHelperClient.shared.restore { [weak self] success, message in
            Task { @MainActor in
                guard let self, self.fanFeatureTransitioning, self.fanFeatureDisabling else { return }
                if success {
                    // SMC accepts automatic-mode writes before the controller has
                    // fully settled. Keep controls locked through that cooldown.
                    try? await Task.sleep(for: .seconds(3))
                    guard self.fanFeatureTransitioning, self.fanFeatureDisabling else { return }
                    self.fanAppliedTargets.removeAll()
                    if self.removingFanHelper {
                        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                            let result = Result { try FanHelperClient.shared.uninstall() }
                            Task { @MainActor in
                                guard let self else { return }
                                self.removingFanHelper = false
                                self.fanFeatureDisabling = false
                                self.fanFeatureTransitioning = false
                                switch result {
                                case .success:
                                    self.finishFanDeactivation()
                                    self.fanHelperResponsive = false
                                    self.fanHelperState = .notInstalled
                                    self.fanHelperUpdateAvailable = false
                                    self.fans = []
                                    self.thermalSensors = []
                                    self.systemMessage = "Fan Helper 제거 완료 · 자동 팬 제어 복구됨"
                                case .failure(let error):
                                    self.resumeAfterFanMaintenance(error, action: "팬 헬퍼 제거")
                                }
                            }
                        }
                        return
                    }
                    self.finishFanDeactivation()
                    self.fanFeatureDisabling = false
                    self.fanFeatureTransitioning = false
                } else if self.fanActivationAttempt < 1 {
                    self.fanActivationAttempt += 1
                    try? await Task.sleep(for: .milliseconds(750))
                    self.attemptFanFeatureDeactivation()
                } else {
                    self.fanActivationAttempt = 0
                    self.removingFanHelper = false
                    self.fanFeatureDisabling = false
                    self.fanFeatureTransitioning = false
                    self.recordNotification("팬 자동 제어 복구 실패: \(message)", kind: .error)
                }
            }
        }
    }

    func setWiFiEnabled(_ value: Bool) {
        wifiEnabled = value
        perform { try SystemServices.setWiFiPower(value) }
    }

    func setLaunchAtLogin(_ value: Bool) {
        launchAtLogin = value
        perform { try SystemServices.setLaunchAtLogin(value) }
    }

    func setMenuBarOnly(_ value: Bool) {
        menuBarOnly = value
        UserDefaults.standard.set(value, forKey: "MenuBarOnly")
        NSApp.setActivationPolicy(value ? .accessory : .regular)
        if !value { NSApp.activate(ignoringOtherApps: true) }
    }

    func setPreventSleep(_ value: Bool) {
        value ? startPreventSleep(minutes: nil) : stopPreventSleep()
    }

    func startPreventSleep(minutes: Int?) {
        startPreventSleep(until: minutes.map { Date().addingTimeInterval(Double($0 * 60)) }, startedAt: .now)
    }

    private func syncLidTimer() {
        let remaining = preventSleepUntil?.timeIntervalSinceNow ?? 15
        let requested = preventSleep && preventSleepWithLidClosed && remaining > 0
        guard requested || lidTimerRequested else { return }
        guard MacHardware.current.hasInternalBattery, lidTimerSupported, !batteryHelperUpdateInProgress else {
            lidTimerGeneration += 1
            lidTimerInFlight = false
            if !lidTimerMessage.isEmpty { lidTimerMessage = "" }
            return
        }

        // A slow reply must still reach the UI. A stop or restart always takes priority.
        guard !lidTimerInFlight || requested != lidTimerRequested else { return }
        lidTimerInFlight = true
        lidTimerGeneration += 1
        let generation = lidTimerGeneration
        if requested != lidTimerRequested {
            lidTimerMessage = requested ? "덮개 잠자기 방지 확인 중…" : "덮개 잠자기 방지 해제 중…"
        }
        lidTimerRequested = requested
        BatteryHelperClient.shared.renewLidTimer(seconds: requested ? min(remaining, 15) : 0) { [weak self] ok, detail in
            Task { @MainActor in
                guard let self, self.lidTimerGeneration == generation else { return }
                self.lidTimerInFlight = false
                let message: String
                if ok {
                    message = requested ? "덮개를 닫아도 잠자기 방지 중" : ""
                } else {
                    self.lidTimerRequested = true // Retry a failed release on the next poll.
                    message = (requested ? "덮개 잠자기 방지 미확인 · " : "해제 미확인 · ") + detail
                }
                if self.lidTimerMessage != message { self.lidTimerMessage = message }
            }
        }
    }

    private func startPreventSleep(until end: Date?, startedAt: Date) {
        defer { syncLidTimer(); publishWidgetState() }
        do {
            try SystemServices.setPreventSleep(true)
        } catch {
            preventSleep = false
            preventSleepUntil = nil
            systemMessage = error.localizedDescription
            return
        }
        preventSleepTask?.cancel()
        preventSleep = true
        preventSleepUntil = end
        preventSleepStartedAt = startedAt
        UserDefaults.standard.set(startedAt, forKey: "PreventSleepStartedAt")
        UserDefaults.standard.set(end == nil, forKey: "PreventSleepAlways")
        if let end { UserDefaults.standard.set(end, forKey: "PreventSleepUntil") }
        else { UserDefaults.standard.removeObject(forKey: "PreventSleepUntil") }
        guard let end else { return }
        preventSleepTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(max(0, end.timeIntervalSinceNow)))
            guard !Task.isCancelled else { return }
            self?.stopPreventSleep()
        }
    }

    func stopPreventSleep() {
        defer { syncLidTimer(); publishWidgetState() }
        preventSleepTask?.cancel()
        preventSleepTask = nil
        preventSleep = false
        preventSleepUntil = nil
        preventSleepStartedAt = nil
        UserDefaults.standard.set(false, forKey: "PreventSleepAlways")
        UserDefaults.standard.removeObject(forKey: "PreventSleepUntil")
        UserDefaults.standard.removeObject(forKey: "PreventSleepStartedAt")
        do { try SystemServices.setPreventSleep(false) }
        catch { systemMessage = error.localizedDescription }
    }

    private func saveBatterySettings() {
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: "BatterySettingsSaved")
        defaults.set(chargeLimit, forKey: "BatteryChargeLimit")
        defaults.set(batteryProtection, forKey: "BatteryProtection")
        defaults.set(allowChargeLimitsBelow80, forKey: "BatteryAllowLimitsBelow80")
        defaults.set(thermalProtection, forKey: "BatteryThermalProtection")
        defaults.set(thermalLimit, forKey: "BatteryThermalLimit")
        defaults.set(sailingMode, forKey: "BatterySailingMode")
        defaults.set(sailingRange, forKey: "BatterySailingRange")
        defaults.set(autoDischarge, forKey: "BatteryAutoDischarge")
        defaults.set(clamshellDischarge, forKey: "BatteryClamshellDischarge")
        defaults.set(autoDischargeTarget, forKey: "BatteryAutoDischargeTarget")
        defaults.set(calibrationMode, forKey: "BatteryCalibrationMode")
    }

    func installBatteryHelper() {
        performBatteryHelperInstall(isUpdate: false)
    }

    func reinstallBatteryHelper() {
        performBatteryHelperInstall(isUpdate: true)
    }

    private func performBatteryHelperInstall(
        isUpdate: Bool,
        completion: ((Bool, String) -> Void)? = nil
    ) {
        guard MacHardware.current.hasInternalBattery else {
            completion?(false, "이 Mac에 내장 배터리가 없습니다.")
            return
        }
        guard !batteryHelperUpdateInProgress, !fanHelperUpdateInProgress else {
            completion?(false, "다른 헬퍼 작업이 진행 중입니다.")
            return
        }
        batteryProbeGeneration += 1
        batteryPolicyApplyTask?.cancel()
        batteryHelperUpdateStage = "관리자 승인 대기 중"
        batteryHelperUpdateInProgress = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let result = Result { try BatteryHelperClient.shared.install() }
            DispatchQueue.main.async {
                guard let self else { return }
                switch result {
                case .success:
                    self.batteryHelperUpdateStage = "Helper 연결 확인 중"
                    self.batteryHelperState = BatteryHelperClient.shared.state
                    self.batteryHelperRevision = BatteryHelperClient.shared.revision
                    BatteryHelperClient.shared.probe { [weak self] responsive, controlAvailable, message in
                        DispatchQueue.main.async {
                            guard let self else { return }
                            if self.batteryHelperResponsive != responsive { self.batteryHelperResponsive = responsive }
                            if self.batteryHelperControlAvailable != controlAvailable { self.batteryHelperControlAvailable = controlAvailable }
                            if self.batteryHelperDiagnostic != message { self.batteryHelperDiagnostic = message }
                            self.batteryHelperUpdateInProgress = false
                            self.syncLidTimer()
                            let resultMessage = controlAvailable
                                ? "Battery Helper \(isUpdate ? "업데이트" : "설치") 완료"
                                : (responsive
                                   ? "Battery Helper 연결됨 · 현재 macOS 펌웨어에서 직접 SMC 제어를 사용할 수 없습니다."
                                   : "Battery Helper 설치됨 · 연결을 확인하세요.")
                            self.systemMessage = resultMessage
                            completion?(controlAvailable, resultMessage)
                            if controlAvailable && completion == nil { self.synchronizeBatteryPolicy() }
                        }
                    }
                case .failure(let error):
                    self.batteryHelperUpdateInProgress = false
                    let message = Self.maintenanceError(error, action: "배터리 헬퍼 설치")
                    self.systemMessage = message
                    completion?(false, message)
                }
            }
        }
    }

    private static func maintenanceError(_ error: Error, action: String) -> String {
        if (error as? CocoaError)?.code == .userCancelled { return "\(action) 취소됨" }
        return "\(action) 실패: \(error.localizedDescription)"
    }

    func uninstallBatteryHelper() {
        guard !batteryHelperUpdateInProgress, !batteryFeatureTransitioning else { return }
        batteryProbeGeneration += 1
        batteryPolicyApplyTask?.cancel()
        batteryHelperUpdateStage = "충전 기본 상태 복구 중"
        batteryHelperUpdateInProgress = true
        guard !nativeChargeLimitAvailable || BMCPowerUIChargeClient.applyLimit(100) else {
            batteryHelperUpdateInProgress = false
            systemMessage = "macOS 충전 설정 복구 실패 · 기존 헬퍼 유지"
            return
        }
        BatteryHelperClient.shared.restore { [weak self] success, message in
            Task { @MainActor in
                guard let self else { return }
                do {
                    guard success else { throw ServiceError("충전 제어 복구 실패: \(message)") }
                    self.batteryHelperUpdateStage = "관리자 승인 대기 중"
                    try await Task.detached { try BatteryHelperClient.shared.uninstall() }.value
                    self.batteryHelperUpdateInProgress = false
                    self.batteryHelperState = .notInstalled
                    self.batteryHelperResponsive = false
                    self.batteryHelperControlAvailable = false
                    self.batteryHelperRevision = 0
                    self.batteryHelperDiagnostic = ""
                    self.disabledFeatures.insert(.battery)
                    UserDefaults.standard.set(self.disabledFeatures.map(\.rawValue), forKey: "DisabledFeatures")
                    self.batteryFeatureRequested = false
                    self.systemMessage = "배터리 헬퍼 제거 완료 · 기본 충전 설정 복구됨"
                } catch {
                    self.batteryHelperUpdateInProgress = false
                    let reason = Self.maintenanceError(error, action: "배터리 헬퍼 제거")
                    self.systemMessage = reason
                    if self.isFeatureEnabled(.battery) {
                        self.applyBatteryPolicy(reportResult: false, recoveringRemoval: true) { [weak self] ok, detail in
                            self?.systemMessage = ok ? reason + " · 기존 정책 재적용됨" : reason + " · 정책 복구 실패: " + detail
                        }
                    }
                }
            }
        }
    }

    func applyBatteryPolicy(
        reportResult: Bool = true,
        attempt: Int = 0,
        recoveringRemoval: Bool = false,
        completion: ((Bool, String) -> Void)? = nil
    ) {
        guard isFeatureEnabled(.battery) else {
            completion?(false, "볼트 기능이 꺼져 있습니다.")
            return
        }
        guard !batteryHelperUpdateInProgress, !batteryFeatureDisabling else {
            completion?(false, "배터리 헬퍼 관리 중입니다.")
            return
        }
        guard !batteryPolicyNeedsUpdate || recoveringRemoval else {
            let message = "클램쉘 보호 적용을 위해 Battery Helper를 업데이트해 주세요."
            if reportResult { systemMessage = message }
            completion?(false, message)
            return
        }
        guard chargeEnforcementAvailable else {
            if reportResult { systemMessage = "배터리 Helper 설치가 필요합니다." }
            completion?(false, "배터리 Helper 설치가 필요합니다.")
            return
        }
        // Store the opt-in separately from the short-lived permission to cut inflow.
        let discharge = autoDischarge && batteryProtection && !calibrationMode
        if nativeChargeLimitAvailable {
            let requestedLimit = batteryProtection && !calibrationMode ? Int(chargeLimit.rounded()) : 100
            let limit = requestedLimit < 80 && !allowChargeLimitsBelow80 ? 80 : requestedLimit
            // The helper owns custom limits. Never replace one with a native 100% request.
            let nativeSuccess = limit < 80 || BMCPowerUIChargeClient.applyLimit(limit)
            let lower = min(limit - 5, max(20, Int(chargeLimit - (sailingMode ? sailingRange : 5))))
            BatteryHelperClient.shared.updatePolicy(
                enabled: batteryProtection || thermalProtection || calibrationMode,
                upper: limit,
                lower: lower,
                temperature: thermalProtection && (thermalControlAvailable || recoveringRemoval) ? thermalLimit : 0,
                autoDischarge: discharge,
                calibrationMode: calibrationMode,
                clamshellDischarge: clamshellDischarge,
                sailingMode: sailingMode && batteryProtection
            ) { [weak self] helperSuccess, helperMessage in
                Task { @MainActor in
                    guard let self else { return }
                    if !nativeSuccess {
                        let message = BMCPowerUIChargeClient.lastErrorMessage() ?? "충전 제한 적용 실패"
                        if reportResult { self.systemMessage = message }
                        completion?(false, message)
                    } else if !helperSuccess {
                        self.batteryHelperControlAvailable = false
                        self.batteryHelperDiagnostic = helperMessage
                        let message = "충전 관리 적용 실패: \(helperMessage)"
                        if reportResult { self.systemMessage = message }
                        completion?(false, message)
                    } else {
                        self.beginBatteryLimitObservation(limit: limit)
                        let message = self.calibrationMode
                            ? "배터리 교정을 시작했습니다."
                            : (self.batteryProtection ? "충전 상한 \(limit)% 설정 전달됨" : "충전 관리 해제됨")
                        if reportResult { self.recordNotification(message, kind: .success) }
                        completion?(true, message)
                    }
                }
            }
            return
        }
        let upper = Int(chargeLimit)
        let lower = min(upper - 5, max(20, Int(chargeLimit - (sailingMode ? sailingRange : 5))))
        BatteryHelperClient.shared.updatePolicy(
            enabled: batteryProtection || thermalProtection || calibrationMode,
            upper: upper,
            lower: lower,
            temperature: thermalProtection && (thermalControlAvailable || recoveringRemoval) ? thermalLimit : 0,
            autoDischarge: discharge,
            calibrationMode: calibrationMode,
            clamshellDischarge: clamshellDischarge,
            sailingMode: sailingMode && batteryProtection
        ) { [weak self] success, message in
            Task { @MainActor in
                guard let self else { return }
                if success {
                    self.beginBatteryLimitObservation(limit: upper)
                    if reportResult { self.recordNotification(message, kind: .success) }
                    self.refresh(refreshDisplays: false)
                    completion?(true, message)
                } else if attempt < 2 {
                    try? await Task.sleep(for: .seconds(1))
                    self.applyBatteryPolicy(reportResult: reportResult, attempt: attempt + 1, recoveringRemoval: recoveringRemoval, completion: completion)
                } else {
                    if reportResult { self.systemMessage = message }
                    completion?(false, message)
                }
            }
        }
    }

    private func scheduleBatteryPolicyApply(reportResult: Bool = true) {
        batteryPolicyApplyTask?.cancel()
        guard isFeatureEnabled(.battery), !batteryFeatureTransitioning, !batteryHelperUpdateInProgress, chargeEnforcementAvailable else { return }
        renewDischarge(active: false)
        batteryLimitObservation.begin(target: nil, now: ProcessInfo.processInfo.systemUptime)
        batteryPolicyApplyTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(reportResult ? 350 : 1_000))
            guard !Task.isCancelled else { return }
            self?.applyBatteryPolicy(reportResult: reportResult)
        }
    }

    private func beginBatteryLimitObservation(limit: Int) {
        guard isFeatureEnabled(.battery), !batteryFeatureDisabling else { return }
        let requested = batteryProtection && !calibrationMode ? Int(chargeLimit.rounded()) : 100
        let effective = nativeChargeLimitAvailable && requested < 80 && !allowChargeLimitsBelow80 ? 80 : requested
        guard limit == effective else { return } // Ignore a reply superseded by a newer target.
        let target = batteryProtection && !calibrationMode && limit < 100 ? limit : nil
        batteryLimitObservation.begin(target: target, now: ProcessInfo.processInfo.systemUptime)
        observeBatteryLimit(SystemServices.battery())
    }

    private func renewDischarge(active: Bool) {
        guard active || dischargeRequested else { return }
        dischargeRequested = active
        dischargeGeneration += 1
        let generation = dischargeGeneration
        let external = active && clamshellDischarge && SystemServices.hasActiveExternalDisplay(excluding: virtualScreen?.displayID)
        BatteryHelperClient.shared.renewDischarge(active: active, externalDisplay: external) { [weak self] ok, message in
            Task { @MainActor in
                guard let self, self.dischargeGeneration == generation else { return }
                if self.batteryHelperDiagnostic != message { self.batteryHelperDiagnostic = message }
                if !ok {
                    self.dischargeRequested = false
                    self.recordNotification("자동 방전 대기 · " + message, kind: .warning)
                }
            }
        }
    }

    private func observeBatteryLimit(_ battery: BatterySnapshot) {
        guard isFeatureEnabled(.battery), !batteryFeatureDisabling else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if ProcessInfo.processInfo.operatingSystemVersion.majorVersion != 27 {
            systemGauging = .inactive
        } else if !battery.adapterPresent || batteryLimitObservation.target == nil {
            gaugingCheckStarted = nil
            systemGauging = .unknown
        } else if now - (gaugingCheckStarted ?? -.infinity) >= (autoDischarge ? 10 : 30) {
            gaugingCheckStarted = now
            Task { @MainActor [weak self] in
                let limit = await Task.detached(priority: .utility) { BMCPowerUIChargeClient.gaugingLimit() }.value
                guard let self, self.gaugingCheckStarted == now else { return }
                let updated = BatteryGauging(reading: limit)
                if self.systemGauging != updated {
                    self.systemGauging = updated
                    self.observeBatteryLimit(SystemServices.battery())
                }
            }
        }

        if let upper = batteryLimitObservation.target, autoDischarge, batteryProtection, !calibrationMode,
           chargeEnforcementAvailable, !batteryPolicyNeedsUpdate, !batteryHelperUpdateInProgress {
            let request = dischargeCycle.request(gauging: systemGauging, level: battery.level, upper: upper,
                                                 pluggedIn: battery.adapterPresent, valid: battery.hasChargingTelemetry,
                                                 full: battery.fullyCharged, charging: battery.isCharging,
                                                 current: battery.currentMilliAmps, now: now)
            renewDischarge(active: request)
        } else {
            renewDischarge(active: false)
        }
        let previous = batteryLimitObservation.state
        batteryLimitObservation.observe(level: battery.level, connected: battery.externalConnected,
            charging: battery.isCharging, current: battery.currentMilliAmps,
            valid: battery.hasChargingTelemetry, now: now, gaugingLimit: dischargeRequested ? nil : systemGauging.target)
        if previous != .delayed, batteryLimitObservation.state == .delayed,
           let message = batteryLimitObservation.message {
            recordNotification(message, kind: .warning)
        }
    }

    func restoreCharging(reportResult: Bool = true) {
        BatteryHelperClient.shared.restore { [weak self] success, message in
            guard reportResult else { return }
            Task { @MainActor in
                self?.systemMessage = success ? message : "충전 제어 복구 실패: \(message)"
            }
        }
    }

    func runSpeedTest() {
        guard !isTestingSpeed else { return }
        isTestingSpeed = true
        speedTestResult = nil
        speedTestMbps = nil
        speedTestUploadMbps = nil
        speedTestLatencyMs = nil
        speedTestProgress = 0
        speedTestTask = Task {
            do {
                let configuration = URLSessionConfiguration.ephemeral
                configuration.timeoutIntervalForRequest = 20
                configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
                let session = URLSession(configuration: configuration)
                defer { session.invalidateAndCancel() }

                speedTestPhase = "지연 시간"
                var latencies: [Double] = []
                for index in 0..<5 {
                    let start = Date()
                    var request = URLRequest(url: URL(string: "https://speed.cloudflare.com/__down?bytes=0&t=\(UUID().uuidString)")!)
                    request.httpMethod = "GET"
                    _ = try await validatedData(for: request, session: session)
                    try Task.checkCancellation()
                    latencies.append(Date().timeIntervalSince(start) * 1_000)
                    speedTestProgress = Double(index + 1) / 15
                }
                speedTestLatencyMs = median(latencies)

                speedTestPhase = "다운로드"
                var downloads: [Double] = []
                for index in 0..<3 {
                    let url = URL(string: "https://speed.cloudflare.com/__down?bytes=10000000&t=\(UUID().uuidString)")!
                    let start = Date()
                    let data = try await validatedData(for: URLRequest(url: url), session: session)
                    guard data.count >= 9_500_000 else { throw ServiceError("다운로드 측정 데이터가 충분하지 않습니다.") }
                    downloads.append(Double(data.count * 8) / Date().timeIntervalSince(start) / 1_000_000)
                    speedTestProgress = 1.0 / 3.0 + Double(index + 1) / 9.0
                }
                speedTestMbps = median(downloads)

                speedTestPhase = "업로드"
                var uploads: [Double] = []
                let payload = Data(repeating: 0x5A, count: 5_000_000)
                for index in 0..<3 {
                    var request = URLRequest(url: URL(string: "https://speed.cloudflare.com/__up?t=\(UUID().uuidString)")!)
                    request.httpMethod = "POST"
                    request.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                    let start = Date()
                    let (_, response) = try await session.upload(for: request, from: payload)
                    try validateHTTPResponse(response)
                    try Task.checkCancellation()
                    uploads.append(Double(payload.count * 8) / Date().timeIntervalSince(start) / 1_000_000)
                    speedTestProgress = 2.0 / 3.0 + Double(index + 1) / 9.0
                }
                speedTestUploadMbps = median(uploads)
                speedTestResult = String(format: "다운로드 %.1f · 업로드 %.1f Mbps", speedTestMbps ?? 0, speedTestUploadMbps ?? 0)
                let sample = SpeedTestSample(
                    id: UUID(), date: .now,
                    downloadMbps: speedTestMbps ?? 0,
                    uploadMbps: speedTestUploadMbps ?? 0,
                    latencyMs: speedTestLatencyMs ?? 0
                )
                speedTestHistory.append(sample)
                if speedTestHistory.count > 30 { speedTestHistory.removeFirst(speedTestHistory.count - 30) }
                if let encoded = try? JSONEncoder().encode(speedTestHistory) {
                    UserDefaults.standard.set(encoded, forKey: "SpeedTestHistory")
                }
                speedTestPhase = "완료"
                speedTestProgress = 1
            } catch is CancellationError {
                speedTestResult = "측정 취소됨"
                speedTestPhase = "취소"
                speedTestProgress = 0
            } catch let error as URLError where error.code == .cancelled {
                speedTestResult = "측정 취소됨"
                speedTestPhase = "취소"
                speedTestProgress = 0
            } catch {
                speedTestResult = "측정 실패"
                speedTestPhase = "오류"
                systemMessage = error.localizedDescription
            }
            isTestingSpeed = false
            speedTestTask = nil
        }
    }

    func cancelSpeedTest() {
        speedTestTask?.cancel()
    }

    func clearSpeedTestHistory() {
        guard !isTestingSpeed else { return }
        UserDefaults.standard.removeObject(forKey: "SpeedTestHistory")
        speedTestHistory.removeAll()
        speedTestResult = nil
        speedTestMbps = nil
        speedTestUploadMbps = nil
        speedTestLatencyMs = nil
        speedTestPhase = "준비"
        speedTestProgress = 0
    }

    private func validatedData(for request: URLRequest, session: URLSession) async throws -> Data {
        let (data, response) = try await session.data(for: request)
        try validateHTTPResponse(response)
        return data
    }

    private func validateHTTPResponse(_ response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
            let code = (response as? HTTPURLResponse)?.statusCode.description ?? "응답 없음"
            throw ServiceError("측정 서버 응답 오류 (\(code))")
        }
    }

    private func median(_ values: [Double]) -> Double {
        let sorted = values.sorted()
        guard !sorted.isEmpty else { return 0 }
        return sorted[sorted.count / 2]
    }

    private func perform(_ action: () throws -> Void) {
        do {
            try action()
            systemMessage = nil
        } catch {
            systemMessage = error.localizedDescription
            refresh()
        }
    }

    func markNotificationsRead() {
        for index in notifications.indices { notifications[index].isRead = true }
    }

    func clearNotifications() {
        notifications.removeAll()
        activeNotification = nil
    }

    func dismissActiveNotification() {
        activeNotification = nil
    }

    private func recordNotification(_ message: String, kind explicitKind: AppNotification.Kind? = nil) {
        let successTerms = ["적용", "복구", "완료", "연결됨", "전환"]
        let warningTerms = ["필요", "승인"]
        let errorTerms = ["실패", "오류", "초과", "error", "Error", "couldn’t", "벗어났"]
        let kind: AppNotification.Kind = explicitKind ?? (errorTerms.contains(where: message.contains)
            ? .error
            : successTerms.contains(where: message.contains)
                ? .success
                : warningTerms.contains(where: message.contains) ? .warning : .error)
        if let latest = notifications.first, latest.message == message, latest.kind == kind { return }
        let title: String = switch kind {
        case .success: "작업 완료"
        case .warning: "확인 필요"
        case .error: "기능 오류"
        }
        let item = AppNotification(title: title, message: message, kind: kind)
        notifications.insert(item, at: 0)
        if notifications.count > 100 { notifications.removeLast(notifications.count - 100) }
        activeNotification = item
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(4))
            guard self?.activeNotification?.id == item.id else { return }
            self?.activeNotification = nil
        }
    }
}
