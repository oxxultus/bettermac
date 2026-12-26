import SwiftUI

struct SettingsView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var model: AppModel
    @Namespace private var navigation
    @State private var showsNotifications = false
    @ObservedObject private var look = MacLook.shared
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Image(nsImage: look.image(look.icon)).resizable().frame(width: 44, height: 44)
                    Text("BetterMac").font(.system(size: 19, weight: .semibold))
                }
                .padding(.horizontal, 15).padding(.vertical, 15)
                ScrollView {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("자주 쓰는 도구").font(.caption).foregroundStyle(.secondary).padding(9)
                        ForEach(Feature.sidebar(excluding: model.hiddenFeatures)) { feature in
                            SidebarButton(feature: feature, navigation: navigation)
                        }
                        Divider().padding(.vertical, 10)
                        Text("환경설정").font(.caption).foregroundStyle(.secondary).padding(9)
                        SidebarButton(feature: .appearance, navigation: navigation)
                        SidebarButton(feature: .appSettings, navigation: navigation).keyboardShortcut(",", modifiers: .command)
                    }
                    .padding(.horizontal, 11)
                    .animation(reduceMotion ? nil : .spring(duration: 0.27, bounce: 0.13), value: model.selectedFeature)
                }
                Divider().padding(.horizontal, 16)
                AppUpdateButton(inSidebar: true).padding(.horizontal, 11).padding(.vertical, 9)
            }
            .background(scheme == .dark ? Color(rgb: 0x1A1C23) : Color.clear)
            .navigationSplitViewColumnWidth(min: 185, ideal: 216, max: 260)
        } detail: {
            DetailView(feature: model.selectedFeature)
                .id(model.selectedFeature)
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
                        .transition(reduceMotion ? .identity : .opacity.combined(with: .scale(scale: 0.97, anchor: .topTrailing)))
                }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: showsNotifications ? 0.19 : 0.14), value: showsNotifications)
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

private struct SidebarButton: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let feature: Feature
    let navigation: Namespace.ID
    @State private var hovered = false

    var body: some View {
        let selected = model.selectedFeature == feature
        Button { model.selectFeature(feature) } label: {
            HStack(spacing: 10) {
                Image(systemName: feature.symbol).frame(width: 20)
                Text(feature.title).fontWeight(.medium)
            }
            .foregroundStyle(selected ? Color.accentColor : Color.primary)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).frame(height: 37)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(Color.accentColor.opacity(0.14))
                        .overlay(alignment: .leading) {
                            Capsule().fill(Color.accentColor).frame(width: 3, height: 16)
                        }
                        .matchedGeometryEffect(id: "current-page", in: navigation)
                        .transition(.identity)
                } else {
                    RoundedRectangle(cornerRadius: 10)
                        .fill(.primary.opacity(hovered ? 0.055 : 0))
                        .animation(reduceMotion ? nil : .easeOut(duration: 0.11), value: hovered)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hovered = $0 }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct DetailView: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var model: AppModel
    let feature: Feature
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isPresented = false
    @State private var showConnectionFailures = false

    var body: some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 20) {
                PageHeader(feature: feature)
                if feature == .battery || feature == .turbine {
                    ControlNotice(model: model, battery: feature == .battery, showUnavailable: showConnectionFailures)
                }

                if model.isTransitioning(feature) {
                    FeatureLoadingState(
                        feature: feature,
                        isDisabling: feature == .battery ? model.batteryFeatureDisabling : model.fanFeatureDisabling
                    )
                } else if model.isFeatureEnabled(feature) {
                    feature.content(model: model)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.leading, 24)
            .padding(.vertical, 24)
            .padding(.trailing, 36)
            .opacity(isPresented || reduceMotion ? 1 : 0.82)
            .offset(y: isPresented || reduceMotion ? 0 : 6)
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
        .background(scheme == .dark ? Color(rgb: 0x111216) : Color(nsColor: .windowBackgroundColor))
        .onAppear {
            if reduceMotion { isPresented = true }
            else {
                withAnimation(.easeOut(duration: 0.20)) { isPresented = true }
            }
        }
    }
}
