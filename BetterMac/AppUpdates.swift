import Combine
import Sparkle
import SwiftUI

@MainActor
private final class UpdateDriver: SPUStandardUserDriver {
    var requestedUpdate: SUAppcastItem?

    override func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState,
                                  reply: @escaping (SPUUserUpdateChoice) -> Void) {
        let requested = requestedUpdate
        requestedUpdate = nil
        if state.stage == .notDownloaded && !item.isInformationOnlyUpdate && !item.isMajorUpgrade {
            // Scheduled checks only light up the button. Never download a different build on a stale click.
            if !state.userInitiated {
                reply(.dismiss)
                return
            }
            if requested?.versionString == item.versionString, requested?.fileURL == item.fileURL {
                reply(.install)
                return
            }
        }
        super.showUpdateFound(with: item, state: state, reply: reply)
    }
}

@MainActor
final class AppUpdates: NSObject, ObservableObject, SPUUpdaterDelegate {
    static let shared = AppUpdates()
    enum Phase { case idle, checking, current, downloading, failed }
    @Published private(set) var phase: Phase = .idle
    @Published private(set) var canCheck = false
    @Published private(set) var automaticallyChecks = false
    @Published private var offer: SUAppcastItem?
    private let driver = UpdateDriver(hostBundle: .main, delegate: nil)
    private lazy var updater = SPUUpdater(hostBundle: .main, applicationBundle: .main,
                                          userDriver: driver, delegate: self)

    private override init() {
        super.init()
        do { try updater.start() } catch {
            phase = .failed
            return
        }
        updater.publisher(for: \.canCheckForUpdates)
            .receive(on: DispatchQueue.main).assign(to: &$canCheck)
        updater.publisher(for: \.automaticallyChecksForUpdates)
            .receive(on: DispatchQueue.main).assign(to: &$automaticallyChecks)
    }

    var version: String? { offer?.displayVersionString }
    var busy: Bool { phase == .checking || phase == .downloading }

    func performAction() {
        guard !busy, updater.canCheckForUpdates, !updater.sessionInProgress else { return }
        if let offer {
            driver.requestedUpdate = offer
            phase = .downloading
            updater.checkForUpdates()
        } else {
            phase = .checking
            updater.checkForUpdateInformation()
        }
    }

    func setAutomaticChecks(_ value: Bool) {
        updater.automaticallyChecksForUpdates = value
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        offer = item
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        offer = nil
        phase = .current
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        driver.requestedUpdate = nil
        if let error = error as NSError? {
            if error.domain == SUSparkleErrorDomain && error.code == SUError.noUpdateError.rawValue {
                offer = nil
                phase = .current
            } else if updateCheck == .updateInformation {
                phase = .failed
            } else {
                phase = .idle
            }
        } else {
            phase = offer == nil ? .current : .idle
        }
    }

    var message: String {
        switch phase {
        case .checking: "GitHub에서 새 버전을 확인하고 있습니다."
        case .current: "설치할 수 있는 새 버전이 없습니다."
        case .failed: "업데이트를 확인하지 못했습니다. 잠시 후 다시 시도하세요."
        case .downloading: "업데이트 창에서 진행 상황을 확인하세요."
        case .idle:
            if let version { "BetterMac \(version)을 다운로드할 수 있습니다. 설치하면 앱이 다시 열립니다." }
            else { "설치할 때 BetterMac이 다시 열립니다. 설정은 유지됩니다." }
        }
    }
}

struct AppUpdateButton: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var updates = AppUpdates.shared
    var compact = true

    private var symbol: String {
        if updates.version != nil { return "arrow.down.circle.fill" }
        switch updates.phase {
        case .current: return "checkmark.circle"
        case .failed: return "exclamationmark.triangle"
        default: return "arrow.triangle.2.circlepath"
        }
    }

    var body: some View {
        let blocked = model.batteryHelperUpdateInProgress || model.fanHelperUpdateInProgress
        let title = updates.version == nil ? "업데이트 확인" : "다운로드"
        let help = blocked ? "헬퍼 작업을 마친 후 업데이트할 수 있습니다." :
            (updates.phase == .idle && updates.version == nil ? "GitHub에서 업데이트 확인" : updates.message)
        Button(action: updates.performAction) {
            HStack(spacing: 5) {
                if updates.busy {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: symbol)
                        .font(.system(size: compact ? 15 : 13, weight: .medium))
                        .foregroundStyle(updates.version == nil ? Color.secondary : Color.accentColor)
                }
                if !compact { Text(updates.busy ? "진행 중" : title) }
            }
            .frame(minWidth: compact ? 24 : nil, minHeight: compact ? 26 : nil)
            .contentShape(Rectangle())
        }
        .disabled(blocked || !updates.canCheck || updates.busy)
        .help(help)
        .accessibilityLabel(updates.busy ? updates.message : (updates.version.map { "BetterMac \($0) 다운로드" } ?? title))
        .accessibilityHint(help)
    }
}
