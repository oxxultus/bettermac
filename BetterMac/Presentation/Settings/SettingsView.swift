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
                    SidebarSettingsButton(isSelected: model.selectedFeature == .appSettings) {
                        model.selectedFeature = .appSettings
                    }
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
                    showsNotifications.toggle()
                } label: {
                    Image(systemName: model.unreadNotificationCount > 0 ? "bell.badge.fill" : "bell")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(model.unreadNotificationCount > 0 ? Color.accentColor : Color.primary, Color.primary)
                }
                .help("알림")
                .accessibilityLabel(model.unreadNotificationCount > 0 ? "읽지 않은 알림 \(model.unreadNotificationCount)개" : "알림")
                .accessibilityAddTraits(showsNotifications ? .isSelected : [])
            }
        }
        // Live readings can rebuild the toolbar item and dismiss a popover anchored to it.
        .overlay {
            if showsNotifications {
                ZStack(alignment: .topTrailing) {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { showsNotifications = false }
                        .accessibilityHidden(true)
                    NotificationCenterView { showsNotifications = false }
                        .padding(.top, 8)
                        .padding(.trailing, 14)
                }
            }
        }
        .onChange(of: showsNotifications) { _, showing in
            if showing { model.markNotificationsRead() }
        }
        .onChange(of: model.activeNotification?.id) { _, id in
            if showsNotifications && id != nil { model.markNotificationsRead() }
        }
        .overlay(alignment: .bottomTrailing) {
            if !showsNotifications, let notification = model.activeNotification {
                InAppNotificationBanner(notification: notification, open: {
                    showsNotifications = true
                }, dismiss: model.dismissActiveNotification)
                .id(notification.id)
                .padding(.bottom, 18)
                .padding(.horizontal, 20)
                .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 8)))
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
        .sheet(isPresented: Binding(
            get: { model.helperBatchStage != nil && !model.automaticHelperSetupInProgress }, set: { _ in }
        )) {
            HelperProgressView(title: "앱 관리", symbol: "shield.lefthalf.filled", stage: model.helperBatchStage ?? "")
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: Binding(
            get: { model.helperBatchStage == nil && model.batteryHelperUpdateInProgress },
            set: { _ in }
        )) {
            HelperProgressView(title: "충전 제어 준비", symbol: "shield.lefthalf.filled", stage: model.batteryHelperUpdateStage)
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: Binding(
            get: { model.helperBatchStage == nil && model.fanHelperUpdateInProgress },
            set: { _ in }
        )) {
            HelperProgressView(title: "팬 제어 준비", symbol: "fan.fill", stage: model.fanHelperUpdateStage)
                .interactiveDismissDisabled()
        }
    }
}

struct SidebarSettingsButton: View {
    let isSelected: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Label(Feature.appSettings.title, systemImage: isSelected ? "gearshape.fill" : "gearshape")
                .fontWeight(isSelected ? .semibold : .regular)
                .foregroundStyle(.primary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .contentShape(Rectangle())
                .background(.primary.opacity(hovered ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 8))
        }
        .onHover { hovered = $0 }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .keyboardShortcut(",", modifiers: .command)
    }
}

private struct DetailView: View {
    @EnvironmentObject private var model: AppModel
    let feature: Feature
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPresented = false
    @State private var showConnectionFailures = false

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
                    ControlNotice(model: model, battery: feature == .battery, showUnavailable: showConnectionFailures)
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
        .task(id: model.helperBatchStage) {
            guard feature == .battery || feature == .turbine else { return }
            showConnectionFailures = false
            guard model.helperBatchStage == nil else { return }
            // Give a new connection time to answer. Approval prompts are always immediate.
            do { try await Task.sleep(for: .seconds(4)) } catch { return }
            showConnectionFailures = true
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
