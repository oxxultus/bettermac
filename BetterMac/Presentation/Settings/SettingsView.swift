import SwiftUI

struct SettingsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var model: AppModel
    @State private var showsNotifications = false

    private var sidebarSelection: Binding<Feature?> {
        Binding(
            get: { model.selectedFeature == .appSettings ? nil : model.selectedFeature },
            set: { feature in
                guard let feature else { return }
                // macOS can send selection changes while List is updating its rows.
                Task { @MainActor in
                    if model.selectedFeature != feature { model.selectedFeature = feature }
                }
            }
        )
    }

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                List(Feature.allCases.filter { $0 != .appSettings }, selection: sidebarSelection) { feature in
                    HStack(spacing: 8) {
                        Label(feature.title, systemImage: feature.symbol)
                        Spacer(minLength: 4)
                        if model.unsupportedFeatures.contains(feature) {
                            Text("미지원").font(.caption).foregroundStyle(.secondary)
                        } else if !model.isFeatureEnabled(feature) {
                            Text("끔").font(.caption).foregroundStyle(.secondary)
                                .accessibilityLabel("기능 꺼짐")
                        }
                    }
                    .tag(feature)
                }

                Divider()

                HStack(spacing: 6) {
                    Button {
                        model.selectedFeature = .appSettings
                    } label: {
                        Label(Feature.appSettings.title, systemImage: Feature.appSettings.symbol)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 10)
                            .frame(height: 30)
                            .background(
                                model.selectedFeature == .appSettings ? Color.accentColor.opacity(0.16) : Color.clear,
                                in: RoundedRectangle(cornerRadius: 6)
                            )
                            .contentShape(Rectangle())
                    }
                    .keyboardShortcut(",", modifiers: .command)
                    AppUpdateButton()
                }
                .padding(8)
                .buttonStyle(.plain)
            }
            .navigationTitle("BetterMac")
            .navigationSplitViewColumnWidth(min: 190, ideal: 220, max: 260)
        } detail: {
            DetailView(feature: model.selectedFeature)
                .id("\(model.selectedFeature.rawValue)-\(model.chargeEnforcementAvailable)")
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    model.markNotificationsRead()
                    showsNotifications = true
                } label: {
                    Image(systemName: model.unreadNotificationCount > 0 ? "bell.badge.fill" : "bell")
                        .symbolRenderingMode(.hierarchical)
                }
                .help("알림")
                .accessibilityLabel("알림 \(model.unreadNotificationCount)개")
            }
        }
        .overlay(alignment: .top) {
            if let notification = model.activeNotification {
                InAppNotificationBanner(notification: notification) {
                    model.dismissActiveNotification()
                }
                .padding(.top, 18)
                .padding(.horizontal, 24)
                .transition(.move(edge: .top).combined(with: .opacity))
                .zIndex(100)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: model.activeNotification)
        .sheet(item: Binding(get: {
            guard let trial = model.displayPreview, case .confirming = trial.phase else { return nil }
            return trial
        }, set: { _ in })) { (trial: DisplayPreview) in
            DisplayConfirmation(trial: trial).environmentObject(model)
        }
        .sheet(isPresented: $showsNotifications) {
            NotificationCenterView()
                .environmentObject(model)
        }
        .sheet(isPresented: Binding(
            get: { model.helperBatchStage != nil }, set: { _ in }
        )) {
            HelperProgressView(title: "헬퍼 관리", symbol: "shield.lefthalf.filled", stage: model.helperBatchStage ?? "")
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: Binding(
            get: { model.helperBatchStage == nil && model.batteryHelperUpdateInProgress },
            set: { _ in }
        )) {
            HelperProgressView(title: "배터리 헬퍼 관리", symbol: "shield.lefthalf.filled", stage: model.batteryHelperUpdateStage)
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: Binding(
            get: { model.helperBatchStage == nil && model.fanHelperUpdateInProgress },
            set: { _ in }
        )) {
            HelperProgressView(title: "팬 헬퍼 관리", symbol: "fan.fill", stage: model.fanHelperUpdateStage)
                .interactiveDismissDisabled()
        }
    }
}

private struct DetailView: View {
    @EnvironmentObject private var model: AppModel
    let feature: Feature
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPresented = false

    private var isFeatureEnabled: Bool { model.isFeatureEnabled(feature) }
    private var isFeatureTransitioning: Bool {
        (feature == .turbine && model.fanFeatureTransitioning) ||
        (feature == .battery && model.batteryFeatureTransitioning)
    }

    @ViewBuilder
    private var featureContent: some View {
        switch feature {
        case .overview: OverviewView()
        case .battery: BatteryView()
        case .display: DisplayView()
        case .turbine: TurbineView()
        case .network: NetworkView()
        case .caffeine: CaffeineView()
        case .appSettings: AppSettingsView()
        }
    }

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader(feature: feature)
                if feature == .battery || feature == .turbine {
                    HelperStatusRow(model: model, battery: feature == .battery)
                    if feature == .turbine && model.fanHelperUpdateAvailable && !model.unsupportedFeatures.contains(feature) {
                        Text("이전 헬퍼에서 센서 연결이 누적될 수 있어 조회를 일시 중단했습니다. 헬퍼 업데이트 후 자동으로 다시 시작합니다.")
                            .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }

                Group {
                    if isFeatureEnabled {
                        if isFeatureTransitioning {
                            FeatureLoadingState(
                                feature: feature,
                                isDisabling: feature == .battery ? model.batteryFeatureDisabling : model.fanFeatureDisabling
                            )
                        } else {
                            featureContent
                        }
                    } else {
                        FeatureDisabledNotice(
                            feature: feature,
                            canEnable: !model.unsupportedFeatures.contains(feature)
                        ) {
                            model.setFeatureEnabled(feature, enabled: true)
                        }
                        .transition(.opacity)
                    }
                }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isFeatureEnabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 24)
            .padding(.vertical, 24)
            .padding(.trailing, 36)
            .opacity(isPresented ? 1 : 0)
            .offset(y: isPresented && !reduceMotion ? 0 : (reduceMotion ? 0 : 8))
        }
        .scrollIndicators(.visible)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            if reduceMotion { isPresented = true }
            else {
                withAnimation(.easeOut(duration: 0.28)) { isPresented = true }
            }
        }
    }
}
