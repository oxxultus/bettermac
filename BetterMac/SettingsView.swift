import SwiftUI
import Charts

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
            get: { model.batteryHelperUpdateInProgress },
            set: { _ in }
        )) {
            HelperProgressView(title: "배터리 헬퍼 관리", symbol: "shield.lefthalf.filled", stage: model.batteryHelperUpdateStage)
                .interactiveDismissDisabled()
        }
        .sheet(isPresented: Binding(
            get: { model.fanHelperUpdateInProgress },
            set: { _ in }
        )) {
            HelperProgressView(title: "팬 헬퍼 관리", symbol: "fan.fill", stage: model.fanHelperUpdateStage)
                .interactiveDismissDisabled()
        }
    }
}

private struct HelperProgressView: View {
    let title: String
    let symbol: String
    let stage: String

    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(Color.accentColor.opacity(0.12))
                    .frame(width: 64, height: 64)
                Image(systemName: symbol)
                    .font(.system(size: 29, weight: .medium))
                    .foregroundStyle(.tint)
            }

            VStack(spacing: 7) {
                Text(title)
                    .font(.title3.weight(.semibold))
                Text(stage)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            ProgressView()
                .controlSize(.large)

            Text("관리자 승인 창이 열려 있다면 암호를 입력해 주세요.")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(width: 390, height: 290)
    }
}

private struct InAppNotificationBanner: View {
    let notification: AppNotification
    let dismiss: () -> Void

    private var color: Color {
        switch notification.kind {
        case .success: .green
        case .warning: .orange
        case .error: .red
        }
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: notification.kind == .success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(color)
                .frame(width: 42, height: 42)
                .background(color.opacity(0.12), in: Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(notification.title)
                    .font(.headline)
                Text(notification.message)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 12)
            Button(action: dismiss) { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help("알림 닫기")
        }
        .frame(width: 440, alignment: .leading)
        .padding(18)
        .background(.ultraThickMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.2), radius: 24, y: 10)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isModal)
    }
}

private struct NotificationCenterView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("알림").font(.title3.weight(.semibold))
                Spacer()
                Button("모두 지우기") { model.clearNotifications() }
                    .disabled(model.notifications.isEmpty)
                Button("닫기") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(16)
            Divider()
            Group {
                if model.notifications.isEmpty {
                    ContentUnavailableView("알림 없음", systemImage: "bell.slash", description: Text("기능 상태와 작업 결과가 여기에 표시됩니다."))
                } else {
                    List(model.notifications) { notification in
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: notification.kind == .success ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                .foregroundStyle(notification.kind == .success ? Color.green : notification.kind == .warning ? Color.orange : Color.red)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(notification.title).fontWeight(.medium)
                                Text(notification.message).foregroundStyle(.secondary)
                                Text(notification.date, style: .time).font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 520, height: 480)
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
        case .audio: AudioView()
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

private struct PageHeader: View {
    @EnvironmentObject private var model: AppModel
    let feature: Feature

    private var featureEnabled: Binding<Bool> {
        Binding(
            get: { model.isFeatureEnabled(feature) },
            set: { model.setFeatureEnabled(feature, enabled: $0) }
        )
    }

    var subtitle: String {
        switch feature {
        case .overview: "항목을 선택하면 세부 설정이 열립니다."
        case .battery: "배터리 충전 및 보호를 관리합니다."
        case .display: "디스플레이 출력 및 밝기를 관리합니다."
        case .turbine:
            model.unsupportedFeatures.contains(.turbine)
                ? "이 Mac에는 제어 가능한 팬이 없습니다."
                : "온도 센서와 팬 속도를 안전 범위 안에서 관리합니다."
        case .audio: "출력 장치와 음량을 한곳에서 관리합니다."
        case .network: "현재 연결 상태와 무선 기능을 확인합니다."
        case .caffeine: "Mac의 잠자기를 원하는 시간까지 확실하게 미룹니다."
        case .appSettings: "메뉴 막대와 앱 실행 방식을 설정합니다."
        }
    }

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: feature.symbol)
                .font(.system(size: 22, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 44, height: 44)
                .background(Color.accentColor.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))

            VStack(alignment: .leading, spacing: 4) {
                Text(feature.title)
                    .font(.title2.weight(.semibold))
                Text(subtitle)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if feature.canDisable {
                Toggle("", isOn: featureEnabled)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .help("\(feature.title) 기능 켜기 또는 끄기")
                    .accessibilityLabel("\(feature.title) 기능 사용")
                    .disabled(model.unsupportedFeatures.contains(feature) ||
                              (feature == .turbine && model.fanFeatureTransitioning) ||
                              (feature == .battery && model.batteryFeatureTransitioning))
            }
        }
    }
}

private struct FeatureDisabledNotice: View {
    let feature: Feature
    let canEnable: Bool
    let enable: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label(canEnable ? "\(feature.title) 기능이 꺼져 있습니다" : "이 Mac에서 사용할 수 없는 기능", systemImage: feature.symbol)
        } description: {
            if canEnable {
                Text("상단 스위치에서 기능을 다시 켜 주세요.")
            } else {
                Text(feature == .battery ? "내장 배터리가 없는 Mac에서는 충전 관리가 필요하지 않습니다." : "팬이 없는 Mac에서는 팬 헬퍼를 설치할 필요가 없습니다.")
            }
        } actions: {
            if canEnable {
                Button("기능 켜기", action: enable)
                    .buttonStyle(.borderedProminent)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 420)
    }
}

private struct FeatureLoadingState: View {
    let feature: Feature
    let isDisabling: Bool

    var body: some View {
        ContentUnavailableView {
            Label(isDisabling ? "\(feature.title) 기능을 끄고 있습니다" : "\(feature.title) 기능을 준비하고 있습니다", systemImage: feature.symbol)
        } description: {
            Text(feature == .battery
                 ? (isDisabling ? "충전 제한과 어댑터 차단을 해제하고 기본 충전 상태로 복구하는 동안 기다려 주세요." : "저장된 설정을 전달하고 실제 충전 상태를 확인합니다. 설정 전달 후 최대 30초 뒤에는 배터리 개요에서 확인을 계속합니다.")
                 : (isDisabling ? "진행 중인 팬 명령을 마치고 macOS 자동 제어가 안정화될 때까지 기다려 주세요." : "팬 상태와 제어 모드를 다시 동기화하는 동안 잠시 기다려 주세요."))
        } actions: {
            ProgressView()
                .controlSize(.large)
        }
        .frame(maxWidth: .infinity, minHeight: 420)
    }
}

private struct BatteryView: View {
    @EnvironmentObject private var model: AppModel
    @State private var protectionHelpHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
                DashboardCard(title: "배터리 개요", symbol: "battery.75percent", helpText: "현재 충전 상태, 온도, 건강도와 사이클을 확인합니다. 아래 그래프에서 최근 잔량과 충전 제한선을 비교하세요.") {
                    BatteryOverview(model: model)
                }

                if model.chargeEnforcementAvailable {
                DashboardCard(
                    title: "충전 관리",
                    symbol: "bolt.fill",
                    minimumHeight: 150,
                    isEnabled: $model.batteryProtection,
                    helpText: "스위치로 기능을 켠 뒤 그래프의 손잡이를 좌우로 드래그해 충전 중지 한도를 정합니다."
                ) {
                    VStack(spacing: 14) {
                        BatteryPolicyEditor(
                            current: Double(model.batteryLevel),
                            target: $model.chargeLimit,
                            targetRange: (model.allowChargeLimitsBelow80 ? 30.0 : 80.0)...100,
                            domain: 0...100,
                            step: 5,
                            unit: "%",
                            accent: .blue,
                            targetLabel: "충전 중지",
                            referenceValue: max(20, model.chargeLimit - (model.sailingMode ? model.sailingRange : 5)),
                            referenceLabel: model.sailingMode ? "재충전 시작" : "재충전 기준",
                            lowerBoundaryLabel: "제한 최소",
                            upperBoundaryLabel: "제한 최대",
                            highlightedRange: { max(20, $0 - (model.sailingMode ? model.sailingRange : 5))...$0 }
                        )
                        Divider()
                        HStack(spacing: 12) {
                            Label {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("80% 미만의 충전 제한 허용")
                                        .font(.subheadline.weight(.semibold))
                                    Text("80% 미만의 한도를 사용합니다. macOS에 맞는 호환 제어를 적용합니다.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            } icon: {
                                Image(systemName: "exclamationmark.triangle")
                                    .foregroundStyle(.orange)
                            }
                            Spacer(minLength: 24)
                            Toggle("80% 미만의 충전 제한 허용", isOn: $model.allowChargeLimitsBelow80)
                                .labelsHidden()
                                .toggleStyle(.switch)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onChange(of: model.allowChargeLimitsBelow80) { _, enabled in
                            if !enabled, model.chargeLimit < 80 { model.chargeLimit = 80 }
                        }
                        Text("충전 상한은 새로 충전할 양을 제한합니다. 이미 상한을 초과한 잔량을 줄이려면 아래에서 자동 방전을 켜세요.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                DashboardCard(
                    title: "상한 초과 시 자동 방전",
                    symbol: "powerplug",
                    minimumHeight: 150,
                    isEnabled: $model.autoDischarge,
                    helpText: "설정한 상한을 초과한 동안 어댑터 공급을 차단해 배터리를 사용합니다. 상한에 도달하면 어댑터 공급을 복구합니다."
                ) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("잔량이 \(Int(model.chargeLimit))%를 넘으면 배터리로 전환하고 \(Int(model.chargeLimit))%에 도달하면 어댑터 전원을 복구합니다. 전환 시 외장 화면이 꺼질 수 있습니다.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Divider()
                        HStack(spacing: 12) {
                            Label {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("클램쉘에서도 자동 방전")
                                        .font(.subheadline.weight(.semibold))
                                    Text("외장 화면이 연결돼 있으면 잠자기 방지를 먼저 확인한 뒤 방전합니다. \(Int(model.chargeLimit))%에 도달하면 어댑터로 돌아갑니다.")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            } icon: {
                                Image(systemName: "laptopcomputer")
                                    .foregroundStyle(.purple)
                            }
                            Spacer(minLength: 24)
                            Toggle("클램쉘에서도 자동 방전", isOn: $model.clamshellDischarge)
                                .labelsHidden()
                                .toggleStyle(.switch)
                                .disabled(model.batteryPolicyNeedsUpdate || !model.autoDischarge)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        if model.batteryPolicyNeedsUpdate {
                            Text("이 옵션을 사용하려면 Battery Helper를 업데이트하세요.").font(.caption)
                        } else if model.autoDischarge && model.clamshellDischarge {
                            Text("외장 화면 보호 중에는 수동 잠자기도 일시 제한됩니다. 화면을 분리하거나 앱을 종료하면 보호를 해제합니다.")
                                .font(.caption).foregroundStyle(.orange)
                        }
                        if model.batteryHelperDiagnostic.contains("클램쉘") || model.batteryHelperDiagnostic.contains("외장 화면 잠자기") {
                            Label(model.batteryHelperDiagnostic, systemImage: "laptopcomputer")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                .disabled(!model.batteryProtection || model.calibrationMode || model.batteryPolicyNeedsUpdate)

                LazyVGrid(
                    columns: [GridItem(.adaptive(minimum: 300), spacing: 16, alignment: .top)],
                    alignment: .leading,
                    spacing: 16
                ) {
                DashboardCard(
                    title: "온도 보호",
                    symbol: "thermometer.medium",
                    minimumHeight: 150,
                    isEnabled: Binding(get: { model.thermalControlAvailable && model.thermalProtection }, set: { model.thermalProtection = $0 }),
                    helpText: "스위치를 켜고 손잡이를 드래그해 35–45°C 기준을 정합니다. 기준 이상이면 충전을 자동 중지합니다."
                ) {
                    VStack(alignment: .leading, spacing: 12) {
                    if !model.customChargeGuardsAvailable {
                        Text("어댑터 공급은 유지하고 기준 온도에서 충전만 보류 요청합니다. 2°C 낮아지면 온도 보류를 해제하며, 충전 반복 방지가 보류 중이면 계속 대기합니다. 실제 충전 차단 효과는 실기 검증 중입니다.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .background(GeometryReader { proxy in
                                Color.clear.preference(key: BatteryProtectionHelpHeight.self, value: proxy.size.height)
                            })
                            .frame(minHeight: protectionHelpHeight, alignment: .topLeading)
                    }
                    BatteryPolicyEditor(
                        current: model.batteryTemperature ?? 20,
                        target: $model.thermalLimit,
                        targetRange: 35...45,
                        domain: 20...50,
                        step: 1,
                        unit: "°C",
                        accent: .green,
                        targetLabel: "충전 중지",
                        lowerBoundaryLabel: "기준 최소",
                        upperBoundaryLabel: "기준 최대",
                        highlightedRange: { 20...$0 }
                    )
                    }
                }
                .disabled(!model.thermalControlAvailable)

                DashboardCard(
                    title: "충전 반복 방지",
                    symbol: "pause.circle.fill",
                    minimumHeight: 150,
                    isEnabled: $model.sailingMode,
                    helpText: "스위치를 켜고 손잡이를 드래그해 재충전 시작점을 정합니다. 제한과 시작점 사이에서는 충전하지 않습니다."
                ) {
                    VStack(alignment: .leading, spacing: 12) {
                    if !model.customChargeGuardsAvailable {
                        Text("실험적 충전 보류 · 어댑터를 끊지 않고 상한에서 충전을 보류 요청하고 하한에서 해제합니다. API 수락은 확인했으며 실제 충전 차단·재개는 실기 검증 중입니다.")
                            .font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .background(GeometryReader { proxy in
                                Color.clear.preference(key: BatteryProtectionHelpHeight.self, value: proxy.size.height)
                            })
                            .frame(minHeight: protectionHelpHeight, alignment: .topLeading)
                    }
                    BatteryPolicyEditor(
                        current: Double(model.batteryLevel),
                        target: Binding(
                            get: { max(20, model.chargeLimit - model.sailingRange) },
                            set: { model.sailingRange = model.chargeLimit - $0 }
                        ),
                        targetRange: max(20, model.chargeLimit - 20)...(model.chargeLimit - 5),
                        domain: 0...100,
                        step: 5,
                        unit: "%",
                        accent: .cyan,
                        targetLabel: "재충전 시작",
                        referenceValue: model.chargeLimit,
                        referenceLabel: "충전 중지",
                        lowerBoundaryLabel: "재충전 최저",
                        upperBoundaryLabel: "재충전 최고",
                        highlightedRange: { $0...model.chargeLimit }
                    )
                    }
                }
                .disabled(model.batteryPolicyNeedsUpdate || !model.batteryProtection)
                }
                .onPreferenceChange(BatteryProtectionHelpHeight.self) { protectionHelpHeight = $0 }

                DashboardCard(
                    title: "배터리 교정",
                    symbol: "slider.horizontal.3",
                    minimumHeight: 150,
                    isEnabled: Binding(
                        get: { model.calibrationMode && model.forcedDischargeAvailable },
                        set: { if model.forcedDischargeAvailable { model.calibrationMode = $0 } }
                    ),
                    helpText: "충전·방전 제어를 지원하는 모델에서 100% 충전 → 15% 방전 → 재충전 → 1시간 유지 순서로 진행합니다."
                ) {
                    VStack(alignment: .leading, spacing: 12) {
                        BatteryTimelineView(steps: [
                            ("battery.100percent", "완전 충전", "100%까지 충전"),
                            ("battery.25percent", "완전 방전", "15%까지 방전"),
                            ("battery.100percent", "재충전", "다시 100%까지"),
                            ("clock", "안정화", "1시간 유지")
                        ])
                        if model.calibrationMode {
                            Label("교정 진행 중 · 충전 관리와 충전 반복 방지는 교정이 끝날 때까지 꺼집니다.", systemImage: "arrow.triangle.2.circlepath")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.blue)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        if !model.forcedDischargeAvailable {
                            Label("현재 제어 경로에서 충전·방전 제어가 확인되지 않아 교정을 사용할 수 없습니다.", systemImage: "exclamationmark.triangle.fill")
                                .font(.caption)
                                .foregroundStyle(.orange)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                } else {
                    ContentUnavailableView(
                        "충전 제어를 사용할 수 없습니다",
                        systemImage: "lock.shield",
                        description: Text(HelperTrust.team == nil
                            ? "배터리 정보는 계속 표시됩니다. 충전 제어에는 팀 서명된 앱과 배터리 헬퍼가 필요합니다."
                            : model.batteryHelperState == .enabled
                                ? "헬퍼 연결과 이 Mac의 충전 제어 지원 여부를 확인하세요."
                                : "충전 제어를 사용하려면 상단에서 배터리 헬퍼를 설치하세요.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 320)
                }
        }
    }
}

private struct HelperStatusRow: View {
    @ObservedObject var model: AppModel
    let battery: Bool
    @State private var confirmingRemoval = false

    private var name: String { battery ? "배터리 헬퍼" : "팬 헬퍼" }
    private var installed: Bool { (battery ? model.batteryHelperState : model.fanHelperState) == .enabled }
    private var update: Bool { battery ? model.batteryHelperUpdateAvailable : model.fanHelperUpdateAvailable }
    private var responsive: Bool { battery ? model.batteryHelperResponsive : model.fanHelperResponsive }
    private var supported: Bool { !model.unsupportedFeatures.contains(battery ? .battery : .turbine) }
    private var monitoring: Bool { supported && (battery || model.fanFeatureRequested) }
    private var busy: Bool {
        model.batteryHelperUpdateInProgress || model.fanHelperUpdateInProgress
            || (battery ? model.batteryFeatureTransitioning : model.fanControlsBusy)
    }
    private var status: String {
        if !supported { return installed ? "설치됨 · 이 Mac에서는 사용 안 함" : "설치 불필요" }
        if HelperTrust.team == nil { return "헬퍼를 사용하려면 팀 서명이 필요합니다" }
        if !installed { return "설치 필요" }
        if battery && update && !model.batteryPolicyNeedsUpdate { return "덮개 잠자기 방지용 업데이트" }
        if update { return "업데이트 필요" }
        if !monitoring { return "설치됨 · 모니터링 꺼짐" }
        if !responsive { return "응답 확인 필요" }
        if battery && !model.batteryHelperControlAvailable { return "연결됨 · 직접 제어 불가" }
        return "연결됨"
    }

    var body: some View {
        HStack(spacing: 10) {
            let ready = installed && !update && responsive && (!battery || model.batteryHelperControlAvailable)
            Image(systemName: ready ? "checkmark.shield.fill" : "shield.lefthalf.filled")
                .foregroundStyle(!monitoring && installed && !update ? Color.secondary : ready ? .green : .orange)
                .accessibilityHidden(true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { summary }
                VStack(alignment: .leading, spacing: 2) { summary }
            }
            Spacer(minLength: 4)
            if !installed && supported && HelperTrust.team != nil {
                Button("설치") { battery ? model.installBatteryHelper() : model.installFanHelper() }
                    .buttonStyle(.borderedProminent)
            } else if installed && HelperTrust.team != nil {
                if supported && (update || (monitoring && !responsive)) {
                    Button(update ? "업데이트" : "재설치") { reinstall() }
                        .buttonStyle(.borderedProminent)
                }
                Menu("관리") {
                    if supported {
                        Button("재설치…") { reinstall() }
                        Divider()
                    }
                    Button("제거…", role: .destructive) { confirmingRemoval = true }
                }
                .fixedSize()
                .accessibilityLabel("\(name) 관리")
            }
        }
        .disabled(busy)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
        .confirmationDialog("\(name)를 제거할까요?", isPresented: $confirmingRemoval, titleVisibility: .visible) {
            Button("제거", role: .destructive) {
                battery ? model.uninstallBatteryHelper() : model.uninstallFanHelper()
            }
            Button("취소", role: .cancel) {}
        } message: {
            Text(battery ? "기본 충전 상태로 복구하고 볼트를 끕니다. 충전 설정은 보관합니다."
                         : "팬을 자동 제어로 복구하고 터빈을 끕니다. 프리셋은 보관합니다.")
        }
    }

    @ViewBuilder private var summary: some View {
        Text(name).font(.callout.weight(.medium))
        Text(status).font(.callout).foregroundStyle(.secondary)
    }

    private func reinstall() {
        battery ? model.reinstallBatteryHelper() : model.reinstallFanHelper()
    }
}

private struct BatteryTimelineView: View {
    let steps: [(symbol: String, label: String, detail: String)]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: step.symbol)
                                .font(.body.weight(.medium))
                                .foregroundStyle(.tint)
                            Spacer()
                            Text("\(index + 1)")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.tint)
                                .frame(width: 20, height: 20)
                                .background(Color.accentColor.opacity(0.12), in: Circle())
                        }
                        Text(step.label)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.primary)
                        Text(step.detail)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 82, alignment: .topLeading)
                    .padding(12)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
                    .overlay {
                        RoundedRectangle(cornerRadius: 10)
                            .stroke(Color(nsColor: .separatorColor).opacity(0.8), lineWidth: 1)
                    }
                    if index < steps.count - 1 {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

private struct BatteryProtectionHelpHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

private struct DashboardCard<Content: View>: View {
    let title: String
    let symbol: String
    let minimumHeight: CGFloat
    let isEnabled: Binding<Bool>?
    let helpText: String?
    let actionTitle: String?
    let actionSymbol: String?
    let actionDisabled: Bool
    let action: (() -> Void)?
    @ViewBuilder let content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    init(title: String, symbol: String, minimumHeight: CGFloat = 220, isEnabled: Binding<Bool>? = nil, helpText: String? = nil, actionTitle: String? = nil, actionSymbol: String? = nil, actionDisabled: Bool = false, action: (() -> Void)? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.minimumHeight = minimumHeight
        self.isEnabled = isEnabled
        self.helpText = helpText
        self.actionTitle = actionTitle
        self.actionSymbol = actionSymbol
        self.actionDisabled = actionDisabled
        self.action = action
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 9) {
                    Image(systemName: symbol)
                        .foregroundStyle(.tint)
                        .frame(width: 28, height: 28)
                        .background(Color.accentColor.opacity(0.12), in: RoundedRectangle(cornerRadius: 7))
                    Text(title).font(.headline)
                }
                if let helpText {
                    InfoTip(helpText)
                }
                Spacer()
                if let actionTitle, let action {
                    Button(action: action) {
                        Label(actionTitle, systemImage: actionSymbol ?? "arrow.right")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 10)
                            .frame(minHeight: 30)
                            .foregroundStyle(.white)
                            .background(Color.accentColor, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .disabled(actionDisabled)
                    .opacity(actionDisabled ? 0.5 : 1)
                }
                if let isEnabled {
                    Toggle("", isOn: isEnabled)
                        .labelsHidden()
                        .toggleStyle(.switch)
                        .accessibilityLabel("\(title) 사용")
                }
            }
            Divider()
            content
                .opacity(isEnabled?.wrappedValue == false ? 0.62 : 1)
                .disabled(isEnabled?.wrappedValue == false)
        }
        .frame(maxWidth: .infinity, minHeight: minimumHeight, alignment: .topLeading)
        .padding(16)
        .background(Color(nsColor: .textBackgroundColor).opacity(0.72), in: RoundedRectangle(cornerRadius: 12))
        .overlay {
            RoundedRectangle(cornerRadius: 12)
                .stroke(isHovering ? Color.accentColor.opacity(0.38) : Color(nsColor: .separatorColor).opacity(0.9), lineWidth: 1)
        }
        .shadow(color: .black.opacity(isHovering ? 0.16 : 0.12), radius: isHovering ? 9 : 4, y: isHovering ? 4 : 2)
        .scaleEffect(isHovering && !reduceMotion ? 1.002 : 1)
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.12)) {
                isHovering = hovering
            }
        }
    }
}

private struct BatteryOverview: View {
    @ObservedObject var model: AppModel

    private var powerStatus: String {
        model.batteryPowerStatus
    }

    private var powerDetail: String {
        if powerStatus != "자동 방전 중" && model.batteryLimitObservation.state == .systemGauging {
            return model.autoDischarge ? "macOS 잔량 보정 · 자동 방전 대기" : "macOS 잔량 보정 중"
        }
        switch powerStatus {
        case "자동 방전 중":
            let source = model.batteryHelperDiagnostic.contains("어댑터 차단 확인") ? "어댑터 차단 확인" : "충전 한도 적용 중 · 어댑터 연결"
            return "\(source) · 목표 \(Int(model.chargeLimit))% · \(abs(model.batteryCurrentMilliAmps).formatted())mA 방전"
        case "어댑터 사용":
            if !model.customChargeGuardsAvailable && !model.sailingMode { return "충전 대기 · 재충전은 시스템 제어" }
            let resume = max(20, Int(model.chargeLimit - (model.sailingMode ? model.sailingRange : 5)))
            return "충전 보류 정책 · \(resume)% 이하에서 해제"
        case "충전 중":
            if model.batteryProtection && model.batteryLevel >= Int(model.chargeLimit) {
                return "상한 \(Int(model.chargeLimit))% 도달 · 아직 충전 중"
            }
            return "\(Int(model.chargeLimit))%까지 충전"
        default:
            let current = abs(model.batteryCurrentMilliAmps).formatted()
            return model.batteryState == "전원 어댑터"
                ? "어댑터 연결됨 · \(current)mA 방전"
                : "\(current)mA 방전"
        }
    }

    @ViewBuilder private var metrics: some View {
        BatteryMetric(title: "상태", value: model.batteryHealth.map { $0 >= 80 ? "정상" : "점검 권장" } ?? "—", symbol: "checkmark.seal")
        BatteryMetric(title: "온도", value: model.batteryTemperature.map { String(format: "%.1f°C", $0) } ?? "—", symbol: "thermometer.medium")
        BatteryMetric(title: "건강도", value: model.batteryHealth.map { "\($0)%" } ?? "—", symbol: "heart.text.square")
        BatteryMetric(title: "사이클", value: model.cycleCount.map(String.init) ?? "—", symbol: "arrow.triangle.2.circlepath")
    }

    var body: some View {
        HStack(alignment: .center, spacing: 26) {
            VStack(alignment: .center, spacing: 12) {
                BatteryStatusGauge(
                    level: model.batteryLevel,
                    status: powerStatus,
                    color: model.batteryPowerState.color
                )
                .id(powerStatus)

                VStack(alignment: .leading, spacing: 5) {
                    BatteryStatusLegend(color: BatteryPowerState.charging.color, title: "충전 중", active: model.batteryPowerState == .charging)
                    BatteryStatusLegend(color: BatteryPowerState.adapter.color, title: "어댑터 사용", active: model.batteryPowerState == .adapter)
                    BatteryStatusLegend(color: BatteryPowerState.automatic.color, title: "자동 방전", active: model.batteryPowerState == .automatic)
                    BatteryStatusLegend(color: BatteryPowerState.battery.color, title: "배터리 사용", active: model.batteryPowerState == .battery)
                }
                .frame(width: 98, alignment: .leading)
            }
            .frame(width: 130, alignment: .center)

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Image(systemName: powerStatus == "자동 방전 중" || powerStatus == "배터리 사용" ? "battery.50percent" : "powerplug")
                    Text(powerStatus)
                        .fontWeight(.semibold)
                    Text(powerDetail)
                        .foregroundStyle(.secondary)
                    Spacer()
                }
                .font(.subheadline)
                .foregroundStyle(powerStatus == "자동 방전 중" ? Color.purple : Color.primary)
                .contentTransition(.numericText())
                .accessibilityElement(children: .combine)
                if model.batteryPowerState != .automatic, let message = model.batteryLimitObservation.message {
                    Text(message)
                        .font(.caption)
                        .foregroundStyle(model.batteryLimitObservation.state == .delayed || model.batteryLimitObservation.state == .aboveLimit
                                         ? Color.orange : Color.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if model.autoDischarge && model.batteryLimitObservation.state == .systemGauging {
                    Text(model.clamshellDischarge
                         ? "완충과 충전 중지가 확인되면 덮개를 닫아도 외장 화면을 보호하면서 상한까지 방전합니다."
                         : "완충과 충전 중지가 확인되면 덮개가 열린 상태에서 상한까지 방전합니다.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if model.batteryLimitObservation.state == .delayed {
                    Button("충전 설정 다시 적용") { model.applyBatteryPolicy() }
                        .disabled(model.batteryFeatureTransitioning || model.batteryHelperUpdateInProgress)
                }
                if powerStatus == "자동 방전 중" {
                    Text(model.batteryHelperDiagnostic.contains("어댑터 차단 확인")
                         ? model.batteryHelperDiagnostic
                         : "설정한 한도보다 높은 상태에서 방전이 관측됩니다. 자동 방전 상태 표시이며, 앱이 어댑터를 차단했다는 뜻은 아닙니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if powerStatus == "배터리 사용", model.batteryState == "전원 어댑터" {
                    Text("어댑터가 연결되어 있지만 배터리 전력이 사용되고 있습니다. 앱의 어댑터 차단은 확인되지 않았으며, 시스템 충전 제어 등 원인은 별도 확인이 필요합니다.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { metrics }
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading, spacing: 12) {
                        metrics
                    }
                }
                if let health = model.batteryHealth {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text("최대 용량")
                            Spacer()
                            Text("\(health)%").monospacedDigit()
                        }
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        GeometryReader { geometry in
                            ZStack(alignment: .leading) {
                                Capsule().fill(Color.secondary.opacity(0.14))
                                Capsule()
                                    .fill(health >= 80 ? Color.green : Color.orange)
                                    .frame(width: geometry.size.width * (min(1, max(0, Double(health) / 100))))
                            }
                        }
                        .frame(height: 8)
                    }
                }
                BatteryHistoryPlot(samples: model.batteryHistory,
                                   limit: model.batteryProtection ? Int(model.chargeLimit) : nil)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
    }
}

private struct BatteryStatusLegend: View {
    let color: Color
    let title: String
    let active: Bool

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text(title)
                .font(.caption2.weight(active ? .semibold : .regular))
                .foregroundStyle(active ? .primary : .secondary)
        }
        .accessibilityLabel("\(title)\(active ? ", 현재 상태" : "")")
    }
}

private struct BatteryStatusGauge: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let level: Int
    let status: String
    let color: Color

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.secondary.opacity(0.16), lineWidth: 11)
            Circle()
                .trim(from: 0, to: min(1, max(0, Double(level) / 100)))
                .stroke(
                    color,
                    style: StrokeStyle(lineWidth: 11, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: level)
            Text("\(level)%")
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .monospacedDigit()
        }
        .frame(width: 90, height: 90)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("배터리 \(level)%, \(status)")
        .help("\(status) · 배터리 \(level)%")
    }
}

private struct BatteryMetric: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: symbol).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).fontWeight(.semibold).monospacedDigit()
            }
        }
        .frame(minWidth: 110, maxWidth: .infinity, alignment: .leading)
    }
}

struct BatteryPolicyEditor: View {
    let current: Double
    @Binding var target: Double
    let targetRange: ClosedRange<Double>
    let domain: ClosedRange<Double>
    let step: Double
    let unit: String
    let accent: Color
    let targetLabel: String
    var referenceValue: Double? = nil
    var referenceLabel: String? = nil
    let lowerBoundaryLabel: String
    let upperBoundaryLabel: String
    let highlightedRange: (Double) -> ClosedRange<Double>
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealProgress = 0.0

    private func position(_ value: Double) -> Double {
        min(max((value - domain.lowerBound) / (domain.upperBound - domain.lowerBound), 0), 1)
    }

    private func updateTarget(location: CGFloat, width: CGFloat) {
        guard width > 0 else { return }
        let ratio = min(max(Double(location / width), 0), 1)
        let raw = domain.lowerBound + ratio * (domain.upperBound - domain.lowerBound)
        let stepped = (raw / step).rounded() * step
        target = min(max(stepped, targetRange.lowerBound), targetRange.upperBound)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("현재 \(current, specifier: "%.1f")\(unit)", systemImage: "circle.fill")
                    .foregroundStyle(current > target ? .orange : accent)
                Spacer()
                Text("\(targetLabel) \(target, specifier: "%.0f")\(unit)")
                    .foregroundStyle(.secondary)
                if !compact, let referenceValue, let referenceLabel {
                    Text("· \(referenceLabel) \(referenceValue, specifier: "%.0f")\(unit)")
                        .foregroundStyle(.tertiary)
                }
            }
            .font(.caption.weight(.medium))
            .monospacedDigit()
            GeometryReader { geometry in
                let width = geometry.size.width
                let range = highlightedRange(target)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.15)).frame(height: 8)
                    Capsule()
                        .fill(accent.opacity(0.55))
                        .frame(width: width * abs(position(range.upperBound) - position(range.lowerBound)) * revealProgress, height: 8)
                        .offset(x: width * min(position(range.lowerBound), position(range.upperBound)))
                    Path { path in
                        for boundary in [targetRange.lowerBound, targetRange.upperBound] {
                            let x = min(max(width * position(boundary), 0.5), width - 0.5)
                            path.move(to: CGPoint(x: x, y: 1))
                            path.addLine(to: CGPoint(x: x, y: 27))
                        }
                    }
                    .stroke(Color.secondary.opacity(0.75), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    Rectangle()
                        .fill(Color.primary.opacity(0.8))
                        .frame(width: 2, height: 18)
                        .offset(x: width * position(target) - 1)
                    Circle()
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .frame(width: 16, height: 16)
                        .overlay(Circle().stroke(accent, lineWidth: 3))
                        .offset(x: width * position(target) - 8)
                    if let referenceValue {
                        Rectangle()
                            .fill(accent.opacity(0.65))
                            .frame(width: 2, height: 14)
                            .offset(x: width * position(referenceValue) - 1)
                        Circle()
                            .fill(accent.opacity(0.85))
                            .frame(width: 9, height: 9)
                            .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                            .offset(x: width * position(referenceValue) - 4.5)
                            .allowsHitTesting(false)
                    }
                    Circle()
                        .fill(current > target ? Color.orange : accent)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 2))
                        .offset(x: width * position(current) - 5.5)
                }
                .frame(height: 28)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { updateTarget(location: $0.location.x, width: width) }
                )
            }
            .frame(height: 28)
            if !compact {
            GeometryReader { geometry in
                let labelWidth: CGFloat = 100
                let width = geometry.size.width
                Text("\(lowerBoundaryLabel) \(targetRange.lowerBound, specifier: "%.0f")\(unit)")
                    .frame(width: labelWidth, alignment: .trailing)
                    .offset(x: min(max(width * position(targetRange.lowerBound) - labelWidth, 0), width - labelWidth))
                Text("\(upperBoundaryLabel) \(targetRange.upperBound, specifier: "%.0f")\(unit)")
                    .frame(width: labelWidth, alignment: .leading)
                    .offset(x: min(max(width * position(targetRange.upperBound), 0), width - labelWidth))
            }
            .frame(height: 14)
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .monospacedDigit()
            }
        }
        .padding(.vertical, 4)
        .onAppear {
            if reduceMotion { revealProgress = 1 }
            else { withAnimation(.easeOut(duration: 0.6)) { revealProgress = 1 } }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("현재 \(current, specifier: "%.0f")\(unit), \(targetLabel) \(target, specifier: "%.0f")\(unit)")
        .accessibilityHint("좌우로 조절하여 기준을 변경합니다.")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: target = min(target + step, targetRange.upperBound)
            case .decrement: target = max(target - step, targetRange.lowerBound)
            @unknown default: break
            }
        }
    }
}

private struct DisplayConfirmation: View {
    @EnvironmentObject private var model: AppModel
    let trial: DisplayPreview

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "display").font(.largeTitle).foregroundStyle(.tint)
            Text("이 화면 설정을 유지할까요?").font(.title2.bold())
            Text(trial.original.name + " · " + trial.title).multilineTextAlignment(.center)
            Text(trial.source == nil ? "유지하면 macOS에 화면 모드를 저장합니다." : "앱을 종료하면 가상 미러링이 해제됩니다.")
                .font(.callout).foregroundStyle(.secondary)
            if case .confirming(let deadline) = trial.phase {
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = max(0, Int(ceil(deadline.timeIntervalSince(context.date))))
                    Text("\(seconds)초 후 이전 설정으로 복구를 시도합니다.")
                        .monospacedDigit().foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 12) {
                Button("되돌리기") { model.restoreDisplay() }.keyboardShortcut(.cancelAction)
                Button("유지") { model.keepDisplay(trial.id) }.buttonStyle(.borderedProminent)
            }
            .controlSize(.large)
        }
        .padding(28).frame(width: 400)
        .interactiveDismissDisabled()
    }
}

private struct DisplayModeControls: View {
    @EnvironmentObject private var model: AppModel
    let display: DisplaySnapshot
    let catalog: DisplayModeCatalog
    @State private var hiDPIOnly = false

    private var hiDPI: [DisplayModeOption] { catalog.resolutions.filter(\.isHiDPI) }
    private var standard: [DisplayModeOption] { catalog.resolutions.filter { !$0.isHiDPI } }

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 265), spacing: 12)], spacing: 12) {
            DisplayControlPanel(title: "화면 크기", symbol: "rectangle.arrowtriangle.2.outward",
                                helpText: "보이는 작업 공간의 크기입니다. HiDPI는 더 많은 픽셀로 글자와 이미지를 그립니다.", minimumHeight: 116) {
                Menu {
                    if !hiDPI.isEmpty {
                        Section("HiDPI") { choices(hiDPI) }
                    }
                    if (!hiDPIOnly || hiDPI.isEmpty) && !standard.isEmpty {
                        Section("일반") { choices(standard) }
                    }
                } label: {
                    SelectionMenuLabel(symbol: "display", value: catalog.current.logical.title)
                }
                .buttonStyle(.plain)
                if hiDPI.isEmpty {
                    Text("macOS에서 제공하는 HiDPI 모드가 없습니다.").font(.caption).foregroundStyle(.secondary)
                } else {
                    Toggle("HiDPI만 보기 (\(hiDPI.count)개)", isOn: $hiDPIOnly)
                        .disabled(standard.isEmpty)
                }
            }
            DisplayControlPanel(title: "주사율", symbol: "gauge.with.dots.needle.50percent",
                                helpText: "같은 화면 크기와 렌더링 해상도를 지원하는 주사율입니다.", minimumHeight: 116) {
                if catalog.rates.count > 1 {
                    Menu {
                        ForEach(catalog.rates) { mode in
                            modeButton(mode, label: mode.rateTitle)
                        }
                    } label: {
                        SelectionMenuLabel(symbol: "waveform", value: catalog.current.rateTitle)
                    }
                    .buttonStyle(.plain)
                } else {
                    Text(catalog.current.rateTitle).font(.headline).monospacedDigit().frame(minHeight: 38)
                }
                Text(catalog.rates.count > 1 ? "화면 크기 변경 시 가장 가까운 주사율을 선택합니다." : "현재 화면 크기에서 선택할 수 있는 주사율이 하나입니다.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        if display.isMirrored {
            Label("미러링을 종료한 뒤 화면 모드를 변경하세요.", systemImage: "rectangle.on.rectangle")
                .font(.callout).foregroundStyle(.secondary)
        } else if (display.nativeModel != nil || display.allowsVirtual) && model.displayPreview?.identity.id != display.id {
            NativeHiDPIControls(display: display, catalog: catalog)
        }
    }

    @ViewBuilder private func choices(_ modes: [DisplayModeOption]) -> some View {
        ForEach(modes) { mode in
            modeButton(mode, label: "\(mode.logical.title) · \(mode.rateTitle)")
        }
    }

    private func modeButton(_ mode: DisplayModeOption, label: String) -> some View {
        Button {
            model.previewDisplay(display, mode: mode)
        } label: {
            if mode == catalog.current { Label(label, systemImage: "checkmark") }
            else { Text(label) }
        }
    }
}

private struct DisplayView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(spacing: 16) {
            if let trial = model.displayPreview {
                HStack(spacing: 12) {
                    if case .preparing = trial.phase {
                        ProgressView().controlSize(.small)
                        Text("화면 모드 확인 중…")
                    } else {
                        Label(trial.original.name + " · " + trial.title, systemImage: "rectangle.on.rectangle")
                    }
                    Spacer()
                    Button(trial.source != nil ? "미러링 해제" : "되돌리기") { model.restoreDisplay() }
                }
                .padding(12).background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
            }
            if model.displays.isEmpty {
                ContentUnavailableView {
                    Label("연결된 디스플레이 없음", systemImage: "display.trianglebadge.exclamationmark")
                } description: {
                    Text("디스플레이 연결을 확인한 뒤 다시 검색하세요.")
                } actions: {
                    Button("다시 검색") { model.reloadDisplays() }
                        .buttonStyle(.borderedProminent)
                }
                .frame(maxWidth: .infinity, minHeight: 260)
            }
            ForEach(model.displays) { display in
                    DashboardCard(title: display.name, symbol: "display", minimumHeight: 0, helpText: "상단에서 현재 출력을 확인하고, 아래 메뉴에서 해상도·주사율을 선택하거나 밝기 슬라이더를 조절합니다.") {
                        if let catalog = display.catalog {
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: 144), spacing: 14)], spacing: 12) {
                                if let panel = display.panelSize {
                                    MetricValue(title: "패널 해상도", value: panel.title, symbol: "display")
                                }
                                MetricValue(title: "렌더링 해상도", value: catalog.current.pixels.title, symbol: "rectangle.inset.filled")
                                MetricValue(title: "화면 배율", value: catalog.current.isHiDPI ? "HiDPI" : "일반", symbol: "sparkles.rectangle.stack")
                                MetricValue(title: "HDR", value: display.hdrCapable ? "지원" : "미지원", symbol: "sun.max")
                            }
                            Divider()
                            DisplayModeControls(display: display, catalog: catalog)
                                .disabled(model.displayPreview != nil || display.isMirrored || model.changingDisplayProfile)
                        }
                        DisplayControlPanel(title: "밝기", symbol: "sun.max", helpText: "내장 화면, DDC/CI 외부 모니터, 소프트웨어 디밍을 자동으로 선택합니다.") {
                            if let brightness = display.brightness {
                                DisplayBrightnessControl(
                                    displayID: display.displayID,
                                    brightness: brightness,
                                    onCommit: { model.setDisplayBrightness(displayID: display.displayID, percent: $0) }
                                )
                                LabeledContent("제어 방식", value: display.brightnessMethod)
                                    .font(.caption)
                            } else {
                                LabeledContent("상태", value: "DDC/CI 필요")
                                Text("이 모니터는 macOS 표준 밝기 제어를 제공하지 않습니다.")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
            }
        }
        .opacity(model.displayFeatureEnabled ? 1 : 0.5)
        .disabled(!model.displayFeatureEnabled)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: model.displayFeatureEnabled)
    }
}

private struct DisplayControlPanel<Content: View>: View {
    let title: String
    let symbol: String
    let helpText: String
    let minimumHeight: CGFloat
    @ViewBuilder let content: Content

    init(title: String, symbol: String, helpText: String, minimumHeight: CGFloat = 0, @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.helpText = helpText
        self.minimumHeight = minimumHeight
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                Image(systemName: symbol).foregroundStyle(.tint)
                Text(title).font(.subheadline.weight(.semibold))
                InfoTip(helpText)
                Spacer()
            }
            content
        }
        .frame(maxWidth: .infinity, minHeight: minimumHeight, alignment: .topLeading)
        .padding(12)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.7), in: RoundedRectangle(cornerRadius: 9))
        .overlay { RoundedRectangle(cornerRadius: 9).stroke(Color(nsColor: .separatorColor).opacity(0.65)) }
    }
}

private struct SelectionMenuLabel: View {
    let symbol: String
    let value: String

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).foregroundStyle(.secondary)
            Text(value).lineLimit(1)
            Spacer()
            Text("선택").font(.caption.weight(.medium)).foregroundStyle(.tint)
            Image(systemName: "chevron.down").font(.caption.weight(.semibold)).foregroundStyle(.tint)
        }
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity, minHeight: 38)
        .background(Color(nsColor: .windowBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
        .overlay { RoundedRectangle(cornerRadius: 7).stroke(Color(nsColor: .separatorColor).opacity(0.8)) }
        .contentShape(Rectangle())
    }
}

private struct DisplayBrightnessControl: View {
    let displayID: CGDirectDisplayID
    let brightness: Double
    let onCommit: (Double) -> Void
    @State private var draft: Double
    @State private var isEditing = false

    init(displayID: CGDirectDisplayID, brightness: Double, onCommit: @escaping (Double) -> Void) {
        self.displayID = displayID
        self.brightness = brightness
        self.onCommit = onCommit
        _draft = State(initialValue: brightness)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Image(systemName: "sun.min")
                Slider(value: $draft, in: 0...100, onEditingChanged: { editing in
                    isEditing = editing
                    if !editing { onCommit(draft) }
                })
                Image(systemName: "sun.max")
                Text("\(Int(draft))%")
                    .monospacedDigit()
                    .frame(width: 42, alignment: .trailing)
            }
            Text(isEditing ? "\(Int(draft))% · 놓으면 적용" : "슬라이더를 놓을 때 모니터에 한 번만 적용됩니다.")
                .font(.caption2)
                .foregroundStyle(isEditing ? Color.accentColor : Color.secondary)
        }
        .onChange(of: brightness) { _, newValue in
            if !isEditing { draft = newValue }
        }
    }
}

private struct TurbineView: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage("SelectedFanPresetID") private var fanPresetID = FanPreset.automatic.rawValue
    @AppStorage("SavedFanPresets") private var savedFanPresets = Data()
    @State private var isApplyingPreset = false
    @State private var showsPresetEditor = false
    @State private var presetName = ""
    @State private var presetPercent = 50.0

    private var controllableFans: [FanReading] { model.fans.filter(\.controllable) }
    private var customPresets: [SavedFanPreset] { (try? JSONDecoder().decode([SavedFanPreset].self, from: savedFanPresets)) ?? [] }

    var body: some View {
        VStack(spacing: 16) {
            if model.fanHelperState == .enabled, !model.fanHelperUpdateAvailable {
                FanSpeedOverviewCard(fans: model.fans)
                DashboardCard(title: "팬 속도", symbol: "fan", minimumHeight: 0, helpText: "자동은 macOS 제어를 사용합니다. 저소음·균형·최대는 하드웨어 최소·최대 RPM 범위 안에서 즉시 적용되며, 사용자 설정은 팬별로 조절합니다.") {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                        ForEach(FanPreset.allCases) { preset in
                            Button {
                                if preset == .temperature {
                                    fanPresetID = preset.rawValue
                                    model.fanCurveEnabled = true
                                    model.refreshThermals()
                                } else if preset == .custom {
                                    model.fanCurveEnabled = false
                                    fanPresetID = preset.rawValue
                                } else {
                                    model.fanCurveEnabled = false
                                    isApplyingPreset = true
                                    apply(preset) { success in
                                        fanPresetID = success ? preset.rawValue : "unconfirmed"
                                        isApplyingPreset = false
                                    }
                                }
                            } label: {
                                VStack(spacing: 6) {
                                    Image(systemName: preset.symbol).font(.title3)
                                    Text(preset.title).font(.caption.weight(.semibold))
                                }
                                .frame(maxWidth: .infinity, minHeight: 58)
                                .contentShape(Rectangle())
                                .background(fanPresetID == preset.rawValue ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(fanPresetID == preset.rawValue ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.06)) }
                            }
                            .buttonStyle(.plain)
                            .disabled(controllableFans.isEmpty || model.fanControlsBusy || model.fanHelperUpdateAvailable)
                        }
                    }
                    if controllableFans.isEmpty {
                        Label(model.fanDiagnostic ?? "팬 제어용 SMC 키를 읽지 못했습니다.", systemImage: "fan.slash")
                            .font(.callout).foregroundStyle(.secondary).padding(.top, 4)
                    } else if fanPresetID == FanPreset.custom.rawValue {
                        ForEach(controllableFans) { fan in FanControlCard(model: model, fan: fan) }
                        Button { preparePresetEditor() } label: {
                            Label("현재 팬 값으로 프리셋 추가", systemImage: "plus")
                                .frame(maxWidth: .infinity, minHeight: 34)
                        }
                        .buttonStyle(.borderedProminent)
                    } else if fanPresetID == FanPreset.temperature.rawValue {
                        TemperatureRangeControl(low: $model.fanCurveLow, high: $model.fanCurveHigh)
                    }
                    if !controllableFans.isEmpty && !customPresets.isEmpty {
                        HStack {
                            Text("내 프리셋").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                            Spacer()
                            Button { removeSelectedPreset() } label: { Image(systemName: "minus") }
                                .disabled(!fanPresetID.hasPrefix("saved:"))
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                            ForEach(customPresets) { preset in
                                Button {
                                    model.fanCurveEnabled = false
                                    isApplyingPreset = true
                                    model.applyFanTargets(preset.fanTargets) { success in
                                        fanPresetID = success ? preset.id : "unconfirmed"
                                        isApplyingPreset = false
                                    }
                                } label: {
                                    VStack(spacing: 5) {
                                        Image(systemName: "slider.horizontal.3")
                                            .font(.title3)
                                        Text(preset.name).font(.caption.weight(.semibold))
                                        Text(presetRPMDescription(preset))
                                            .font(.caption2).foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .minimumScaleFactor(0.75)
                                    }
                                    .frame(maxWidth: .infinity, minHeight: 64)
                                    .contentShape(Rectangle())
                                    .background(fanPresetID == preset.id ? Color.accentColor.opacity(0.14) : Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                                    .overlay { RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(fanPresetID == preset.id ? Color.accentColor.opacity(0.7) : Color.primary.opacity(0.06)) }
                                }
                                .buttonStyle(.plain)
                                .disabled(model.fanControlsBusy || model.fanHelperUpdateAvailable)
                            }
                        }
                    }
                    if isApplyingPreset {
                        ProgressView("팬 제어 적용 중…")
                            .controlSize(.small)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else if fanPresetID == "unconfirmed" {
                        Label("팬 설정 적용을 확인하지 못했습니다. 알림의 오류 내용을 확인하세요.", systemImage: "exclamationmark.triangle")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                }

                DashboardCard(title: "온도 센서", symbol: "thermometer.medium", minimumHeight: 0, helpText: "Apple Silicon에서는 IOHID, 팬과 보조 값은 AppleSMC에서 5초마다 읽습니다. 센서는 분류와 이름순으로 고정되어 값이 갱신돼도 위치가 바뀌지 않습니다.") {
                    if model.thermalSensors.isEmpty {
                        ContentUnavailableView("읽을 수 있는 센서 없음", systemImage: "thermometer.medium", description: Text("이 Mac에서 접근 가능한 IOHID 또는 SMC 온도 센서를 찾지 못했습니다."))
                            .frame(maxWidth: .infinity, minHeight: 120)
                    } else {
                        VStack(spacing: 18) {
                            ForEach(SensorCategory.allCases) { category in
                                let sensors = model.thermalSensors.filter { SensorCategory.sensorCategory(for: $0) == category }
                                if !sensors.isEmpty { SensorGroup(category: category, sensors: sensors) }
                            }
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $showsPresetEditor) {
            VStack(spacing: 18) {
                Text("팬 프리셋 추가").font(.title2.weight(.semibold))
                TextField("프리셋 이름", text: $presetName).textFieldStyle(.roundedBorder)
                VStack(spacing: 10) {
                        ForEach(controllableFans) { fan in
                            HStack {
                                Text(fan.name).frame(width: 70, alignment: .leading)
                                Slider(value: Binding(
                                    get: { model.fanTargets[fan.id] ?? Double(fan.currentRPM) },
                                    set: { model.fanTargets[fan.id] = $0 }
                                ), in: Double(fan.minimumRPM)...Double(fan.maximumRPM), step: 50)
                                TextField("RPM", value: Binding(
                                    get: { Int(model.fanTargets[fan.id] ?? Double(fan.currentRPM)) },
                                    set: { model.fanTargets[fan.id] = Double(min(max($0, fan.minimumRPM), fan.maximumRPM)) }
                                ), format: .number)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 76)
                            }
                        }
                }
                HStack {
                    Button("취소") { showsPresetEditor = false }
                    Spacer()
                    Button("추가") { addPreset() }
                        .buttonStyle(.borderedProminent)
                        .disabled(presetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(24)
            .frame(width: 380)
        }
    }

    private func addPreset() {
        var presets = customPresets
        let preset = SavedFanPreset(
            name: presetName.trimmingCharacters(in: .whitespacesAndNewlines),
            kind: .fixed,
            ratio: presetPercent / 100,
            fanTargets: Dictionary(uniqueKeysWithValues: controllableFans.map { ($0.id, Int(model.fanTargets[$0.id] ?? Double($0.currentRPM))) }),
            lowTemperature: model.fanCurveLow,
            highTemperature: model.fanCurveHigh
        )
        presets.append(preset)
        savedFanPresets = (try? JSONEncoder().encode(presets)) ?? Data()
        presetName = ""
        presetPercent = 50
        fanPresetID = preset.id
        showsPresetEditor = false
    }

    private func preparePresetEditor() {
        for fan in controllableFans where model.fanTargets[fan.id] == nil {
            model.fanTargets[fan.id] = Double(fan.currentRPM)
        }
        showsPresetEditor = true
    }

    private func removeSelectedPreset() {
        let presets = customPresets.filter { $0.id != fanPresetID }
        savedFanPresets = (try? JSONEncoder().encode(presets)) ?? Data()
        fanPresetID = FanPreset.automatic.rawValue
    }

    private func presetRPMDescription(_ preset: SavedFanPreset) -> String {
        let values = controllableFans.compactMap { fan -> String? in
            guard let rpm = preset.fanTargets[fan.id] else { return nil }
            return "\(fan.name) \(rpm.formatted())"
        }
        return values.isEmpty ? "저장된 RPM 없음" : values.joined(separator: " · ") + " RPM"
    }

    private func apply(_ preset: FanPreset, completion: @escaping (Bool) -> Void) {
        switch preset {
        case .automatic: model.applyFanPreset(ratio: nil, completion: completion)
        case .quiet: model.applyFanPreset(ratio: 0.25, completion: completion)
        case .balanced: model.applyFanPreset(ratio: 0.55, completion: completion)
        case .maximum: model.applyFanPreset(ratio: 1, completion: completion)
        case .temperature: completion(true)
        case .custom: completion(true)
        }
    }
}

private struct FanSpeedOverviewCard: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let fans: [FanReading]

    var body: some View {
        DashboardCard(title: "팬 모니터", symbol: "gauge.with.dots.needle.67percent", minimumHeight: 0, helpText: "각 팬의 현재 회전 속도를 하드웨어 최소·최대 RPM 범위에 비례해 표시합니다.") {
            if fans.isEmpty {
                ContentUnavailableView("팬 정보를 기다리는 중", systemImage: "fan", description: Text("Fan Helper에서 회전 속도를 불러오고 있습니다."))
                    .frame(maxWidth: .infinity, minHeight: 90)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: min(max(fans.count, 1), 3)), spacing: 12) {
                    ForEach(fans) { fan in
                        let span = max(fan.maximumRPM - fan.minimumRPM, 1)
                        let progress = min(max(Double(fan.currentRPM - fan.minimumRPM) / Double(span), 0), 1)
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 10) {
                                Image(systemName: "fan.fill")
                                    .font(.title2)
                                    .foregroundStyle(Color.accentColor)
                                    .rotationEffect(.degrees(Double(fan.currentRPM % 360)))
                                    .animation(reduceMotion ? nil : .linear(duration: 0.6), value: fan.currentRPM)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(fan.name).font(.subheadline.weight(.semibold))
                                    Text("\(fan.currentRPM.formatted()) RPM")
                                        .font(.title3.weight(.bold)).monospacedDigit()
                                }
                                Spacer()
                                Text("\(Int(progress * 100))%")
                                    .font(.caption.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
                            }
                            GeometryReader { geometry in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.secondary.opacity(0.14))
                                    Capsule().fill(Color.accentColor.gradient)
                                        .frame(width: geometry.size.width * progress)
                                }
                            }
                            .frame(height: 8)
                            .animation(reduceMotion ? nil : .smooth(duration: 0.55), value: progress)
                            HStack {
                                Text("최소 \(fan.minimumRPM.formatted())")
                                Spacer()
                                Text("최대 \(fan.maximumRPM.formatted())")
                            }
                            .font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .padding(14)
                        .background(Color.secondary.opacity(0.055), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay { RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.primary.opacity(0.07)) }
                    }
                }
            }
        }
    }
}

struct SavedFanPreset: Codable, Identifiable {
    enum Kind: String, Codable { case fixed, temperature }
    let uuid: UUID
    var name: String
    var kind: Kind
    var ratio: Double
    var fanTargets: [Int: Int]
    var lowTemperature: Double
    var highTemperature: Double
    var id: String { "saved:\(uuid.uuidString)" }

    init(name: String, kind: Kind, ratio: Double, fanTargets: [Int: Int], lowTemperature: Double, highTemperature: Double) {
        uuid = UUID()
        self.name = name
        self.kind = kind
        self.ratio = min(max(ratio, 0), 1)
        self.fanTargets = fanTargets
        self.lowTemperature = lowTemperature
        self.highTemperature = highTemperature
    }
}

enum FanPreset: String, CaseIterable, Identifiable {
    case automatic, quiet, balanced, maximum, temperature, custom
    var id: String { rawValue }
    var title: String { switch self {
    case .automatic: "자동"; case .quiet: "저소음"; case .balanced: "균형"; case .maximum: "최대"; case .temperature: "온도 연동"; case .custom: "사용자 설정"
    } }
    var symbol: String { switch self {
    case .automatic: "a.circle"; case .quiet: "speaker.slash"; case .balanced: "gauge.with.dots.needle.50percent"; case .maximum: "fan.fill"; case .temperature: "thermometer.medium"; case .custom: "slider.horizontal.3"
    } }
}

private struct TemperatureSensorRow: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let sensor: ThermalSensorReading
    let category: SensorCategory
    private var progress: Double { min(max((sensor.value - 30) / 70, 0), 1) }
    private var color: Color { sensor.value >= 85 ? .red : sensor.value >= 70 ? .orange : .green }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                Image(systemName: category.symbol)
                    .foregroundStyle(category.color)
                    .frame(width: 18)
                Text(category.displayName(for: sensor))
                    .font(.subheadline.weight(.medium))
                    .lineLimit(1)
                Spacer()
                HStack(spacing: 2) {
                    Text(sensor.value, format: .number.precision(.fractionLength(1))).monospacedDigit()
                    Text("°C").foregroundStyle(.secondary)
                }
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.13))
                    Capsule().fill(color).frame(width: geometry.size.width * progress)
                }
            }
            .frame(height: 7)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.35), value: progress)
        }
        .padding(12)
        .background(category.color.opacity(0.055), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(Color.primary.opacity(0.07), lineWidth: 1)
        }
    }
}

private struct SensorGroup: View {
    let category: SensorCategory
    let sensors: [ThermalSensorReading]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: category.symbol).foregroundStyle(category.color)
                Text(category.title).font(.headline)
                Text("\(sensors.count)").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                Spacer()
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 4), spacing: 10) {
                ForEach(sensors) { sensor in
                    TemperatureSensorRow(sensor: sensor, category: category)
                }
            }
        }
    }
}

private enum SensorCategory: Int, CaseIterable, Identifiable {
    case cpu, gpu, soc, ssd, battery, power, ambient, system

    var id: Int { rawValue }
    var title: String { switch self {
    case .cpu: "CPU"; case .gpu: "GPU"; case .soc: "SoC"; case .ssd: "SSD"
    case .battery: "배터리"; case .power: "전원"; case .ambient: "주변"; case .system: "시스템"
    } }
    var symbol: String { switch self {
    case .cpu, .soc: "cpu"; case .gpu: "square.stack.3d.up"; case .ssd: "internaldrive"
    case .battery: "battery.75percent"; case .power: "bolt.fill"; case .ambient: "wind"; case .system: "thermometer.medium"
    } }
    var color: Color { switch self {
    case .cpu: .blue; case .gpu: .purple; case .soc: .indigo; case .ssd: .cyan
    case .battery: .green; case .power: .orange; case .ambient: .mint; case .system: .secondary
    } }

    static func sensorCategory(for sensor: ThermalSensorReading) -> Self {
        let value = "\(sensor.name) \(sensor.id)".lowercased()
        if value.contains("gpu") { return .gpu }
        if value.contains("cpu") || value.contains("performance") || value.contains("efficiency") { return .cpu }
        if value.contains("soc") || value.contains("tdie") || value.contains("acc") { return .soc }
        if value.contains("ssd") || value.contains("nand") || value.contains("storage") { return .ssd }
        if value.contains("battery") || value.contains("배터리") { return .battery }
        if value.contains("power") || value.contains("pmu") || value.contains("supply") { return .power }
        if value.contains("ambient") || value.contains("주변") { return .ambient }
        return .system
    }

    func displayName(for sensor: ThermalSensorReading) -> String {
        let parts = sensor.name.split(separator: "·", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        return parts.count == 2 ? parts[1] : sensor.name
    }
}

private struct FanControlCard: View {
    @ObservedObject var model: AppModel
    let fan: FanReading
    @State private var rpmText: String
    @FocusState private var rpmFieldFocused: Bool

    init(model: AppModel, fan: FanReading) {
        self.model = model
        self.fan = fan
        _rpmText = State(initialValue: String(Int(model.fanTargets[fan.id] ?? Double(fan.currentRPM))))
    }

    private var manual: Binding<Bool> {
        Binding(
            get: { model.fanManualModes[fan.id] ?? false },
            set: { value in
                guard !model.fanControlsBusy else { return }
                if value { model.setFanTarget(fan, rpm: model.fanTargets[fan.id] ?? Double(fan.currentRPM)) }
                else { model.setFanAutomatic(fan) }
            }
        )
    }

    var body: some View {
        DashboardCard(title: fan.name, symbol: "fan", minimumHeight: 0, helpText: "자동은 macOS가 팬을 제어합니다. 고정 모드에서는 슬라이더를 놓을 때 RPM을 적용하며 하드웨어 최소·최대 범위로 제한됩니다.") {
            HStack(spacing: 18) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("현재").font(.caption).foregroundStyle(.secondary)
                    Text("\(fan.currentRPM) RPM").font(.title2.weight(.semibold)).monospacedDigit()
                }
                Spacer()
                if fan.controllable {
                    Picker("제어 방식", selection: manual) {
                        Text("자동").tag(false)
                        Text("고정").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 150)
                } else {
                    Text("모니터링 전용")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }
            if fan.controllable {
                HStack(spacing: 10) {
                    Text("\(fan.minimumRPM)").font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                    Slider(value: Binding(
                        get: { model.fanTargets[fan.id] ?? Double(fan.currentRPM) },
                        set: {
                            model.fanTargets[fan.id] = $0
                            if !rpmFieldFocused { rpmText = String(Int($0)) }
                        }
                    ), in: Double(fan.minimumRPM)...Double(fan.maximumRPM), step: 50, onEditingChanged: { editing in
                        if !editing, manual.wrappedValue { model.setFanTarget(fan, rpm: model.fanTargets[fan.id] ?? Double(fan.currentRPM)) }
                    })
                    .disabled(!manual.wrappedValue || model.fanCurveEnabled)
                    Text("\(fan.maximumRPM)").font(.caption2).foregroundStyle(.secondary).monospacedDigit()
                    TextField("RPM", text: $rpmText)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 78)
                    .focused($rpmFieldFocused)
                    .onSubmit { applyRPMText() }
                    .onChange(of: rpmFieldFocused) { _, focused in if !focused { applyRPMText() } }
                    .disabled(!manual.wrappedValue || model.fanCurveEnabled)
                }
                let target = Int(model.fanTargets[fan.id] ?? Double(fan.currentRPM))
                let isTransitioning = abs(fan.currentRPM - target) > 100
                Text(model.fanCurveEnabled ? "온도 연동이 현재 RPM을 자동 계산합니다." : manual.wrappedValue ? "목표 \(target) RPM\(isTransitioning ? " · 회전 속도 전환 중" : " · 적용됨")" : "macOS 자동 제어")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
            } else {
                Text("이 모델은 팬 제어용 SMC 키를 공개하지 않아 속도만 표시합니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .disabled(model.fanControlsBusy || model.fanHelperUpdateAvailable)
    }

    private func applyRPMText() {
        guard !model.fanControlsBusy else { return }
        guard let entered = Int(rpmText.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            rpmText = String(Int(model.fanTargets[fan.id] ?? Double(fan.currentRPM)))
            return
        }
        let rpm = min(max(entered, fan.minimumRPM), fan.maximumRPM)
        rpmText = String(rpm)
        model.fanTargets[fan.id] = Double(rpm)
        if manual.wrappedValue { model.setFanTarget(fan, rpm: Double(rpm)) }
    }
}

private struct TemperatureRangeControl: View {
    @Binding var low: Double
    @Binding var high: Double
    @State private var draggingLow: Bool?
    private let bounds = 30.0...100.0

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Label("최소 회전", systemImage: "fan").foregroundStyle(.secondary)
                Text("\(Int(low))°C").monospacedDigit().fontWeight(.semibold)
                Spacer()
                Label("최대 회전", systemImage: "fan.fill").foregroundStyle(.secondary)
                Text("\(Int(high))°C").monospacedDigit().fontWeight(.semibold)
            }
            GeometryReader { geometry in
                let width = max(geometry.size.width - 20, 1)
                let lowX = 10 + width * (low - bounds.lowerBound) / (bounds.upperBound - bounds.lowerBound)
                let highX = 10 + width * (high - bounds.lowerBound) / (bounds.upperBound - bounds.lowerBound)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.16)).frame(height: 8).padding(.horizontal, 10)
                    Capsule().fill(Color.accentColor.opacity(0.75))
                        .frame(width: max(highX - lowX, 0), height: 8)
                        .offset(x: lowX)
                    rangeHandle(x: lowX)
                    rangeHandle(x: highX)
                }
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            let normalized = min(max((value.location.x - 10) / width, 0), 1)
                            let temperature = (bounds.lowerBound + normalized * (bounds.upperBound - bounds.lowerBound)).rounded()
                            if draggingLow == nil { draggingLow = abs(temperature - low) <= abs(temperature - high) }
                            if draggingLow == true { low = min(temperature, high - 5) }
                            else { high = max(temperature, low + 5) }
                        }
                        .onEnded { _ in draggingLow = nil }
                )
            }
            .frame(height: 28)
            HStack {
                Text("30°C"); Spacer(); Text("온도에 따라 RPM 자동 보간"); Spacer(); Text("100°C")
            }
            .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(.top, 4)
    }

    private func rangeHandle(x: Double) -> some View {
        Circle()
            .fill(.background)
            .overlay(Circle().stroke(Color.accentColor, lineWidth: 3))
            .shadow(color: .black.opacity(0.14), radius: 3, y: 1)
            .frame(width: 20, height: 20)
            .offset(x: x - 10)
    }
}

private struct AudioView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        DashboardCard(
            title: "오디오 출력",
            symbol: "speaker.wave.2",
            minimumHeight: 0,
            helpText: "출력 장치 메뉴에서 스피커를 선택하고 음량 슬라이더를 조절합니다. 오른쪽 버튼으로 즉시 음소거할 수 있습니다.",
            actionTitle: model.mute ? "음소거 해제" : "음소거",
            actionSymbol: model.mute ? "speaker.wave.2.fill" : "speaker.slash.fill",
            action: { model.setMuted(!model.mute) }
        ) {
                HStack(spacing: 16) {
                    MetricValue(title: "현재 장치", value: model.audioDeviceName, symbol: "hifispeaker")
                    MetricValue(title: "음량", value: "\(Int(model.volume))%", symbol: model.mute ? "speaker.slash" : "speaker.wave.2")
                    MetricValue(title: "상태", value: model.mute ? "음소거" : "재생 가능", symbol: "waveform")
                }
                Divider()
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 220), spacing: 12), count: 2), alignment: .leading, spacing: 12) {
                    DisplayControlPanel(title: "출력 장치", symbol: "hifispeaker.2", helpText: "macOS 기본 오디오 출력 장치를 변경합니다. HDMI·DisplayPort 장치는 음량 제어를 지원하지 않을 수 있습니다.", minimumHeight: 88) {
                        Menu {
                            ForEach(model.audioDevices) { device in
                                Button {
                                    model.setOutputDevice(device.id)
                                } label: {
                                    if device.id == model.audioDeviceID {
                                        Label(device.name, systemImage: "checkmark")
                                    } else {
                                        Text(device.name)
                                    }
                                }
                            }
                        } label: {
                            SelectionMenuLabel(symbol: "hifispeaker.fill", value: model.audioDeviceName)
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity)
                    DisplayControlPanel(title: "음량", symbol: "speaker.wave.3", helpText: "현재 출력 장치의 음량과 음소거를 제어합니다.", minimumHeight: 88) {
                        HStack(spacing: 10) {
                            Slider(value: Binding(
                                get: { model.volume },
                                set: { model.setVolume($0) }
                            ), in: 0...100)
                                .frame(maxWidth: .infinity)
                                .disabled(model.mute)
                            Text("\(Int(model.volume))%")
                                .monospacedDigit()
                                .frame(width: 38, alignment: .trailing)
                        }
                        Text(model.mute ? "음소거 중에는 음량 제어가 비활성화됩니다." : "변경 사항은 즉시 적용됩니다.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
}

private struct NetworkView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealHistory = false
    @State private var confirmClearHistory = false

    var body: some View {
        VStack(spacing: 16) {
            DashboardCard(
                title: "인터넷 속도",
                symbol: "speedometer",
                minimumHeight: 0,
                helpText: "오른쪽 ‘측정’을 눌러 지연 시간·다운로드·업로드를 순서대로 측정합니다. 진행 중에는 같은 버튼으로 취소할 수 있습니다.",
                actionTitle: model.isTestingSpeed ? "취소" : "측정",
                actionSymbol: model.isTestingSpeed ? "xmark" : "play.fill",
                actionDisabled: !model.isTestingSpeed && !model.wifiEnabled && !model.ethernetConnected,
                action: { model.isTestingSpeed ? model.cancelSpeedTest() : model.runSpeedTest() }
            ) {
                HStack(spacing: 16) {
                    MetricValue(title: "다운로드", value: model.speedTestMbps.map { String(format: "%.1f Mbps", $0) } ?? "—", symbol: "arrow.down.circle")
                    MetricValue(title: "업로드", value: model.speedTestUploadMbps.map { String(format: "%.1f Mbps", $0) } ?? "—", symbol: "arrow.up.circle")
                    MetricValue(title: "지연 시간", value: model.speedTestLatencyMs.map { String(format: "%.0f ms", $0) } ?? "—", symbol: "timer")
                }
                if model.isTestingSpeed {
                    ProgressView(value: model.speedTestProgress).tint(.accentColor)
                }
                HStack {
                    Text(model.isTestingSpeed ? "\(model.speedTestPhase) 측정 중…" : (model.speedTestResult ?? "측정 준비"))
                    Spacer()
                    Text("Cloudflare에 접속 IP가 전달됩니다 · 측정당 약 45 MB")
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            if !model.speedTestHistory.isEmpty {
                DashboardCard(title: "측정 기록", symbol: "chart.xyaxis.line", minimumHeight: 190,
                              helpText: "최근 30건의 속도 측정 결과가 이 Mac에 저장됩니다.",
                              actionTitle: "기록 삭제", actionSymbol: "trash",
                              actionDisabled: model.isTestingSpeed, action: { confirmClearHistory = true }) {
                    Chart(model.speedTestHistory) { sample in
                        LineMark(x: .value("시간", sample.date), y: .value("다운로드", sample.downloadMbps))
                            .foregroundStyle(by: .value("항목", "다운로드"))
                            .symbol(by: .value("항목", "다운로드"))
                        LineMark(x: .value("시간", sample.date), y: .value("업로드", sample.uploadMbps))
                            .foregroundStyle(by: .value("항목", "업로드"))
                            .symbol(by: .value("항목", "업로드"))
                    }
                    .chartYAxisLabel("Mbps")
                    .frame(height: 125)
                    .scaleEffect(x: revealHistory || reduceMotion ? 1 : 0.001, anchor: .leading)
                    .opacity(revealHistory || reduceMotion ? 1 : 0.35)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.7), value: revealHistory)
                }
                .alert("측정 기록을 모두 삭제할까요?", isPresented: $confirmClearHistory) {
                    Button("취소", role: .cancel) {}
                    Button("삭제", role: .destructive) { model.clearSpeedTestHistory() }
                } message: {
                    Text("이 Mac에 저장된 측정 기록 \(model.speedTestHistory.count)건을 삭제합니다. 되돌릴 수 없습니다.")
                }
            }
            if !model.wifiEnabled && !model.ethernetConnected {
                HStack(spacing: 12) {
                    Image(systemName: "network.slash").foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("네트워크 연결 없음").fontWeight(.medium)
                        Text("연결 후 다시 확인하면 속도 측정을 사용할 수 있습니다.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("다시 확인") { model.refresh() }.controlSize(.small)
                }
                .padding(12)
                .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 10))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 240), spacing: 16), count: 2), spacing: 16) {
                DashboardCard(title: "Wi-Fi", symbol: "wifi", minimumHeight: 160, isEnabled: Binding(
                    get: { model.wifiEnabled },
                    set: { model.setWiFiEnabled($0) }
                ), helpText: "오른쪽 스위치로 Wi‑Fi를 켜거나 끕니다. 연결된 네트워크, IP 주소, 링크 속도와 신호 세기를 확인할 수 있습니다.") {
                LabeledContent("네트워크", value: model.wifiEnabled ? model.networkName : "연결 안 됨")
                LabeledContent("IP 주소", value: model.wifiEnabled ? model.ipAddress : "—")
                LabeledContent("링크 속도", value: model.wifiEnabled ? String(format: "%.0f Mbps", model.wifiRate) : "—")
                LabeledContent("신호 세기", value: model.wifiEnabled ? "\(model.wifiRSSI) dBm" : "—")
                }
                DashboardCard(title: "유선 네트워크", symbol: "cable.connector", minimumHeight: 160, helpText: "연결된 이더넷 어댑터와 링크 상태를 확인합니다. 협상 속도는 공유기와 Mac 사이의 최대 연결 속도입니다.") {
                LabeledContent("어댑터", value: model.ethernetName)
                Divider()
                LabeledContent("상태", value: model.ethernetConnected ? "연결됨" : "연결 안 됨")
                Divider()
                LabeledContent("협상 속도", value: model.ethernetSpeed)
                }
            }
        }
        .onAppear {
            if reduceMotion { revealHistory = true }
            else { withAnimation(.easeOut(duration: 0.7)) { revealHistory = true } }
        }
    }
}

private struct MetricValue: View {
    let title: String
    let value: String
    let symbol: String

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: symbol).foregroundStyle(.secondary).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.system(.title3, design: .rounded, weight: .semibold)).monospacedDigit().lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct CaffeineView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showsCustomDuration = false
    @State private var customHours = "1"
    @State private var customMinutes = "0"

    private var parsedMinutes: Int? {
        guard let hours = Int(customHours), let minutes = Int(customMinutes),
              (0...24).contains(hours), (0...59).contains(minutes) else { return nil }
        let total = hours * 60 + minutes
        return (1...1440).contains(total) ? total : nil
    }

    private var configuredMinutes: Int? {
        guard model.preventSleep,
              let start = model.preventSleepStartedAt,
              let end = model.preventSleepUntil else { return nil }
        return Int((end.timeIntervalSince(start) / 60).rounded())
    }

    private func isActive(_ duration: SleepPreventionDuration) -> Bool {
        configuredMinutes == duration.rawValue
    }

    private var customIsActive: Bool {
        guard let configuredMinutes else { return false }
        return !SleepPreventionDuration.allCases.contains { $0.rawValue == configuredMinutes }
    }

    var body: some View {
        DashboardCard(title: "졸피뎀 타이머", symbol: "pills.fill", minimumHeight: 0, helpText: "시간 버튼을 누르면 즉시 시작합니다. 사용자 지정은 시·분을 직접 입력하고, 항상 켜기는 직접 끌 때까지 잠자기를 막습니다.") {
            CaffeineStatusClock(model: model)
            Divider()
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 4), spacing: 12) {
                ForEach(SleepPreventionDuration.allCases) { duration in
                    CaffeineDurationButton(title: duration.title, symbol: duration.rawValue < 60 ? "timer" : "clock", active: isActive(duration)) {
                        withAnimation(.easeInOut(duration: 0.22)) {
                            model.startPreventSleep(minutes: duration.rawValue)
                        }
                    }
                }
                CaffeineDurationButton(title: "사용자 지정", symbol: "slider.horizontal.3", active: customIsActive) {
                    showsCustomDuration = true
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 12) {
                CaffeineDurationButton(title: "항상 켜기", symbol: "infinity", active: model.preventSleep && model.preventSleepUntil == nil) {
                    withAnimation(.easeInOut(duration: 0.22)) { model.startPreventSleep(minutes: nil) }
                }
                CaffeineDurationButton(title: "끄기", symbol: "power", active: !model.preventSleep) {
                    withAnimation(.easeInOut(duration: 0.22)) { model.stopPreventSleep() }
                }
            }
            if MacHardware.current.hasInternalBattery {
                Divider()
                VStack(alignment: .leading, spacing: 6) {
                    Toggle("화면을 닫아도 잠자기 방지", isOn: $model.preventSleepWithLidClosed)
                        .toggleStyle(.switch)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if model.preventSleepWithLidClosed {
                        if model.batteryHelperUpdateInProgress {
                            Text(model.batteryHelperUpdateStage)
                        } else if !model.lidTimerSupported {
                            Text("덮개를 닫아도 유지하려면 배터리 헬퍼가 필요합니다.")
                            if HelperTrust.team != nil {
                                let installed = model.batteryHelperState == .enabled
                                Button(installed ? "배터리 헬퍼 업데이트" : "배터리 헬퍼 설치") {
                                    if installed { model.reinstallBatteryHelper() }
                                    else { model.installBatteryHelper() }
                                }
                                .disabled(model.batteryFeatureTransitioning || model.fanHelperUpdateInProgress)
                            } else {
                                Text("팀 서명된 BetterMac을 설치해 주세요.")
                            }
                        }
                        Text("타이머가 켜진 동안 수동 잠자기도 제한될 수 있습니다. 가방에 넣기 전에 타이머를 꺼 주세요.")
                            .foregroundStyle(.secondary)
                    } else {
                        Text("켜 두면 타이머가 작동할 때만 적용됩니다.").foregroundStyle(.secondary)
                    }
                    if !model.lidTimerMessage.isEmpty {
                        Text(model.lidTimerMessage).fontWeight(.medium)
                    }
                }
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .sheet(isPresented: $showsCustomDuration) {
            CustomSleepDurationEditor(
                hours: $customHours,
                minutes: $customMinutes,
                parsedMinutes: parsedMinutes,
                cancel: { showsCustomDuration = false }
            ) {
                guard let parsedMinutes else { return }
                model.startPreventSleep(minutes: parsedMinutes)
                showsCustomDuration = false
            }
            .frame(width: 420)
        }
    }
}

private struct CaffeineStatusClock: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            let remaining = max(0, model.preventSleepUntil?.timeIntervalSince(context.date) ?? 0)
            let total = max(1, model.preventSleepUntil?.timeIntervalSince(model.preventSleepStartedAt ?? context.date) ?? 1)
            let progress = model.preventSleepUntil == nil ? (model.preventSleep ? 1.0 : 0.0) : min(max(remaining / total, 0), 1)
            VStack(spacing: 14) {
                HStack(alignment: .firstTextBaseline) {
                    Text(model.preventSleep ? "졸피뎀 작동 중" : "졸피뎀 꺼짐")
                        .font(.title3.weight(.semibold))
                    Spacer()
                    if let end = model.preventSleepUntil, model.preventSleep {
                        Text("\(end.formatted(date: .omitted, time: .shortened))에 종료")
                            .font(.caption).foregroundStyle(.secondary)
                    } else {
                        Text(model.preventSleep ? "직접 끌 때까지 유지됩니다." : "아래에서 유지 시간을 선택하세요.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                HStack(alignment: .firstTextBaseline, spacing: 18) {
                    clockUnit(value: clockValues(remaining).hours, label: "시간")
                    Text(":").font(.system(size: 44, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
                    clockUnit(value: clockValues(remaining).minutes, label: "분")
                    Text(":").font(.system(size: 44, weight: .medium, design: .rounded)).foregroundStyle(.secondary)
                    clockUnit(value: clockValues(remaining).seconds, label: "초")
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 8)
                .contentTransition(.numericText())
                .animation(reduceMotion ? nil : .linear(duration: 0.2), value: Int(remaining))

                VStack(spacing: 7) {
                    HStack {
                        Text("남은 시간")
                        Spacer()
                        Text("\(Int((progress * 100).rounded()))%")
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)

                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.secondary.opacity(0.14))
                            Capsule()
                                .fill(Color.accentColor)
                                .frame(width: geometry.size.width * progress)
                        }
                    }
                    .frame(height: 10)
                    .animation(reduceMotion ? nil : .linear(duration: 1), value: progress)
                }
            }
            .padding(.vertical, 8)
        }
    }

    private func clockValues(_ remaining: TimeInterval) -> (hours: String, minutes: String, seconds: String) {
        guard model.preventSleep, model.preventSleepUntil != nil else {
            return model.preventSleep ? ("∞", "∞", "∞") : ("00", "00", "00")
        }
        let seconds = Int(remaining)
        let hours = seconds / 3600
        let minutes = (seconds % 3600) / 60
        return (String(format: "%02d", hours), String(format: "%02d", minutes), String(format: "%02d", seconds % 60))
    }

    private func clockUnit(value: String, label: String) -> some View {
        VStack(spacing: 3) {
            Text(value)
                .font(.system(size: 54, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .frame(minWidth: 92)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }
}

private struct CaffeineDurationButton: View {
    let title: String
    let symbol: String
    let active: Bool
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 8) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: symbol).font(.title3)
                    if active {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.caption2)
                            .offset(x: 14, y: -8)
                    }
                }
                Text(title).font(.subheadline.weight(.semibold))
            }
            .foregroundStyle(active ? Color.white : Color.primary)
            .frame(maxWidth: .infinity, minHeight: 70)
            .background(
                active ? Color.accentColor : Color(nsColor: .controlBackgroundColor),
                in: RoundedRectangle(cornerRadius: 9)
            )
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .stroke(active ? Color.accentColor : Color(nsColor: .separatorColor).opacity(0.75), lineWidth: active ? 2 : 1)
            }
            .shadow(color: active ? Color.accentColor.opacity(0.22) : .black.opacity(isHovering ? 0.12 : 0.06), radius: isHovering ? 7 : 3, y: 2)
            .scaleEffect(isHovering && !reduceMotion ? 1.015 : 1)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.14)) { isHovering = hovering }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: active)
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

private struct CustomSleepDurationEditor: View {
    @Binding var hours: String
    @Binding var minutes: String
    let parsedMinutes: Int?
    let cancel: () -> Void
    let apply: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "timer")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.tint)
                .frame(width: 46, height: 46)
                .background(Color.accentColor.opacity(0.12), in: Circle())
            Text("사용자 지정").font(.title3.weight(.semibold))
            Text("최대 24시간까지 설정할 수 있습니다.")
                .font(.caption).foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            HStack(alignment: .bottom, spacing: 18) {
                durationField("시간", text: $hours)
                durationField("분", text: $minutes)
            }
            .frame(maxWidth: .infinity)
            if parsedMinutes == nil {
                Text("시간은 0~24, 분은 0~59이며 총 1분 이상이어야 합니다.")
                    .font(.caption2).foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            }
            Divider()
            HStack(spacing: 10) {
                Button("취소", action: cancel)
                    .keyboardShortcut(.cancelAction)
                Button("적용", action: apply)
                    .buttonStyle(.borderedProminent)
                    .disabled(parsedMinutes == nil)
                    .keyboardShortcut(.defaultAction)
            }
            .frame(maxWidth: .infinity)
        }
        .padding(24)
    }

    private func durationField(_ label: String, text: Binding<String>) -> some View {
        VStack(spacing: 7) {
            TextField("0", text: text)
                .textFieldStyle(.roundedBorder)
                .font(.title2.monospacedDigit())
                .multilineTextAlignment(.center)
                .frame(width: 86)
                .onChange(of: text.wrappedValue) { _, value in
                    text.wrappedValue = String(value.filter(\.isNumber).prefix(2))
                }
            Text(label)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
        }
    }
}

private struct UpdateCard: View {
    @ObservedObject private var updates = AppUpdates.shared

    var body: some View {
        DashboardCard(title: "앱 업데이트", symbol: "arrow.triangle.2.circlepath", minimumHeight: 0,
                      helpText: "GitHub 공개 릴리스에서 서명된 업데이트를 확인합니다. 설치를 선택하면 앱을 교체하고 다시 엽니다. 헬퍼 업데이트는 볼트와 터빈에서 따로 진행하세요.") {
            HStack {
                Toggle("새 버전 자동 확인", isOn: Binding(
                    get: { updates.automaticallyChecks }, set: updates.setAutomaticChecks
                ))
                Spacer()
                AppUpdateButton(compact: false)
            }
            Text(updates.message)
                .font(.caption)
                .foregroundStyle(updates.phase == .failed ? Color.orange : Color.secondary)
        }
    }
}

struct AppSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var document: LegalDocument?

    var body: some View {
        VStack(spacing: 16) {
            UpdateCard()
            MenuBarCustomizationCard(model: model)
            DashboardCard(title: "앱 실행", symbol: "power", minimumHeight: 0, helpText: "메뉴 막대에서만 실행하면 Dock에서 BetterMac 아이콘이 숨겨집니다.") {
                Toggle("로그인할 때 BetterMac 열기", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                Toggle("메뉴 막대에서만 실행", isOn: Binding(
                    get: { model.menuBarOnly },
                    set: { model.setMenuBarOnly($0) }
                ))
            }
            DashboardCard(title: "개인정보 및 약관", symbol: "hand.raised", minimumHeight: 0) {
                HStack(spacing: 16) {
                    ForEach([LegalDocument.privacy, .terms]) { item in
                        Button(item.title) { document = item }
                    }
                }
                Text("인터넷 연결 없이 읽을 수 있습니다. 측정 기록은 네트워크에서 삭제할 수 있습니다.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            BuildInfoView()
        }
        .sheet(item: $document) { LegalSheet(document: $0) }
    }
}

private struct BuildInfoView: View {
    private static let version: String = {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "—"
        let build = info?["CFBundleVersion"] as? String ?? "—"
        return "BetterMac \(version) (\(build))"
    }()

    private static let source = Bundle.main.url(forResource: "BetterMacBuild", withExtension: "txt")
        .flatMap { try? String(contentsOf: $0, encoding: .utf8) }?
        .split(separator: "\n").map(String.init) ?? []

    var body: some View {
        HStack {
            Text(Self.version)
            Spacer()
            if let digest = Self.source.first {
                Text("소스 ID  \(digest.prefix(12))")
                    .monospaced()
                    .help(Self.source.joined(separator: "\n"))
                Button {
                    let info = [Self.version, "SHA-256  \(digest)"] + Self.source.dropFirst().map { "Git  \($0)" }
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(info.joined(separator: "\n"), forType: .string)
                } label: {
                    Image(systemName: "doc.on.doc")
                }
                .buttonStyle(.borderless)
                .help("버전, 소스 ID 및 Git 정보 복사")
                .accessibilityLabel("빌드 정보 복사")
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 4)
    }
}

private struct MenuBarCustomizationCard: View {
    @ObservedObject var model: AppModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered: MenuBarItem?

    private var visible: [MenuBarItem] { model.visibleMenuBarItems }
    private var available: [MenuBarItem] {
        MenuBarItem.allCases.filter { model.isFeatureEnabled($0.feature) && !model.menuBarItems.contains($0) }
    }

    var body: some View {
        DashboardCard(title: "메뉴 막대 구성", symbol: "menubar.rectangle", minimumHeight: 0,
                      helpText: "화살표로 순서를 바꾸거나 메뉴 막대의 편집 화면에서 카드를 드래그하세요. 빈칸에는 뒤에 있는 1열 카드가 먼저 들어갑니다.") {
            VStack(alignment: .leading, spacing: 12) {
                if visible.isEmpty {
                    Text("표시할 카드가 없습니다. 아래에서 카드를 추가하거나 사이드바에서 기능을 켜세요.")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                } else {
                    SummaryPackedLayout(spans: visible.map(model.menuBarWidth), rowHeight: 36, spacing: 6) {
                        ForEach(visible) { item in
                            HStack(spacing: 6) {
                                Image(systemName: item.symbol).foregroundStyle(.tint)
                                Text(item.title).lineLimit(1)
                            }
                            .font(.callout.weight(.medium))
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .background(Color.accentColor.opacity(hovered == item ? 0.21 : 0.08),
                                        in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("메뉴 막대 배치 미리보기")

                    ForEach(visible) { item in
                        row(item, included: true)
                    }
                }
                if model.menuBarItems.contains(.chargeLimit), model.isFeatureEnabled(.battery),
                   !visible.contains(.chargeLimit) {
                    Divider()
                    row(.chargeLimit, included: true)
                    Label(model.batteryProtection ? "충전 제어를 사용할 수 있을 때 충전 제한 카드가 표시됩니다."
                          : "볼트에서 충전 보호를 켜면 충전 제한 카드가 표시됩니다.", systemImage: "eye.slash")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if !available.isEmpty {
                    Divider()
                    Text("추가할 수 있는 카드").font(.subheadline.weight(.medium)).foregroundStyle(.secondary)
                    ForEach(available) { item in
                        row(item, included: false)
                    }
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: visible)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: model.menuBarWidths)
        }
    }

    private func row(_ item: MenuBarItem, included: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.symbol).foregroundStyle(.secondary).frame(width: 20)
            Text(item.title)
            Spacer(minLength: 4)
            if visible.contains(item) {
                HStack(spacing: 2) {
                    moveButton(item, by: -1, disabled: item == visible.first)
                    moveButton(item, by: 1, disabled: item == visible.last)
                }
            }
            Picker("카드 크기", selection: Binding(
                get: { model.menuBarWidth(item) },
                set: { model.menuBarWidths[item.rawValue] = $0 }
            )) {
                Text("1열").tag(1)
                Text("2열").tag(2)
            }
            .pickerStyle(.segmented).labelsHidden().frame(width: 96)
            .accessibilityLabel("\(item.title) 카드 크기")
            Button {
                if included {
                    guard model.menuBarItems.count > 1 else { return }
                    model.menuBarItems.removeAll { $0 == item }
                } else {
                    model.menuBarItems.append(item)
                }
            } label: {
                Image(systemName: included ? "minus.circle" : "plus.circle.fill")
                    .font(.system(size: 16))
                    .foregroundStyle(included ? Color.secondary : Color.accentColor)
                    .frame(width: 24, height: 24)
            }
            .buttonStyle(.plain)
            .disabled(included && model.menuBarItems.count == 1)
            .help(included ? "메뉴 막대에서 제거" : "메뉴 막대에 추가")
            .accessibilityLabel("\(item.title) \(included ? "제거" : "추가")")
        }
        .frame(minHeight: 26)
        .contentShape(Rectangle())
        .onHover { inside in hovered = inside ? item : nil }
    }

    private func moveButton(_ item: MenuBarItem, by offset: Int, disabled: Bool) -> some View {
        let label = offset < 0 ? "앞으로 이동" : "뒤로 이동"
        return Button { model.moveMenuBarItem(item, by: offset) } label: {
            Image(systemName: offset < 0 ? "chevron.up" : "chevron.down")
                .font(.caption.weight(.semibold)).frame(width: 24, height: 24)
        }
        .buttonStyle(.borderless)
        .disabled(disabled)
        .accessibilityLabel("\(item.title) \(label)")
        .help(label)
    }
}

struct SleepPreventionMenu: View {
    @ObservedObject var model: AppModel
    var compact = false
    @State private var isHovering = false
    @State private var showsPicker = false
    @State private var showsCustomEditor = false
    @State private var customHours = "1"
    @State private var customMinutes = "0"

    private var parsedMinutes: Int? {
        guard let hours = Int(customHours), let minutes = Int(customMinutes),
              (0...24).contains(hours), (0...59).contains(minutes) else { return nil }
        let total = hours * 60 + minutes
        return (1...1440).contains(total) ? total : nil
    }

    private var configuredMinutes: Int? {
        guard model.preventSleep, let start = model.preventSleepStartedAt, let end = model.preventSleepUntil else { return nil }
        return Int((end.timeIntervalSince(start) / 60).rounded())
    }

    var body: some View {
        Button { showsPicker.toggle() } label: {
            if compact {
                HStack {
                    Image(systemName: "clock")
                    Text(model.preventSleep ? "시간 변경" : "시간 선택")
                    Spacer()
                    Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                }
                .font(.system(size: 12, weight: .medium)).foregroundStyle(Color.accentColor)
                .padding(.horizontal, 12).frame(maxWidth: .infinity, minHeight: 30)
                .background(Color.accentColor.opacity(isHovering ? 0.16 : 0.09), in: RoundedRectangle(cornerRadius: 10))
                .overlay { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.accentColor.opacity(0.22)) }
            } else {
                Label(model.preventSleep ? model.preventSleepStatus : "켜기", systemImage: model.preventSleep ? "pills.fill" : "pills")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 10)
                    .frame(minHeight: 30)
                    .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
                    .overlay { RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor), lineWidth: 0.5) }
            }
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: !compact, vertical: true)
        .accessibilityLabel("졸피뎀 타이머 시간 선택")
        .onHover { isHovering = $0 }
        .popover(isPresented: $showsPicker, arrowEdge: .trailing) {
            VStack(spacing: 14) {
                HStack {
                    if showsCustomEditor {
                        Button { showsCustomEditor = false } label: { Image(systemName: "chevron.left") }
                            .buttonStyle(.borderless)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(showsCustomEditor ? "사용자 지정" : "졸피뎀 타이머").font(.headline)
                        Text(showsCustomEditor ? "최대 24시간" : model.preventSleepStatus)
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: "pills.fill").foregroundStyle(.tint)
                }
                Divider()

                if showsCustomEditor {
                    HStack(spacing: 16) {
                        compactDurationField("시간", text: $customHours)
                        compactDurationField("분", text: $customMinutes)
                    }
                    if parsedMinutes == nil {
                        Text("1분 이상, 최대 24시간까지 입력하세요.")
                            .font(.caption2).foregroundStyle(.red)
                    }
                    Button("적용") { applyCustomDuration() }
                        .buttonStyle(.borderedProminent)
                        .disabled(parsedMinutes == nil)
                        .frame(maxWidth: .infinity)
                } else {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                        ForEach(SleepPreventionDuration.allCases) { duration in
                            pickerButton(duration.title, symbol: duration.rawValue < 60 ? "timer" : "clock", active: configuredMinutes == duration.rawValue) {
                                model.startPreventSleep(minutes: duration.rawValue)
                                showsPicker = false
                            }
                        }
                        pickerButton("사용자 지정", symbol: "slider.horizontal.3", active: configuredMinutes.map { value in !SleepPreventionDuration.allCases.contains { $0.rawValue == value } } ?? false) {
                            showsCustomEditor = true
                        }
                    }
                    HStack(spacing: 8) {
                        pickerButton("항상 켜기", symbol: "infinity", active: model.preventSleep && model.preventSleepUntil == nil) {
                            model.startPreventSleep(minutes: nil)
                            showsPicker = false
                        }
                        pickerButton("끄기", symbol: "power", active: !model.preventSleep) {
                            model.stopPreventSleep()
                            showsPicker = false
                        }
                    }
                }
            }
            .padding(16)
            .frame(width: 300)
        }
    }

    private func pickerButton(_ title: String, symbol: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: active ? "checkmark.circle.fill" : symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(active ? Color.white : Color.primary)
                .frame(maxWidth: .infinity, minHeight: 38)
                .background(active ? Color.accentColor : Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 7))
                .overlay { RoundedRectangle(cornerRadius: 7).stroke(Color(nsColor: .separatorColor).opacity(active ? 0 : 0.7)) }
        }
        .buttonStyle(.plain)
    }

    private func compactDurationField(_ label: String, text: Binding<String>) -> some View {
        VStack(spacing: 5) {
            TextField("0", text: text)
                .textFieldStyle(.roundedBorder)
                .font(.title3.monospacedDigit())
                .multilineTextAlignment(.center)
                .frame(width: 74)
                .onChange(of: text.wrappedValue) { _, value in text.wrappedValue = String(value.filter(\.isNumber).prefix(2)) }
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func applyCustomDuration() {
        guard let parsedMinutes else { return }
        model.startPreventSleep(minutes: parsedMinutes)
        showsPicker = false
        showsCustomEditor = false
    }
}

private struct InfoTip: View {
    let text: String
    @State private var isPresented = false

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        Button {
            isPresented.toggle()
        } label: {
            Image(systemName: "questionmark.circle")
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .help(text)
        .popover(isPresented: $isPresented, arrowEdge: .top) {
            Text(text)
                .font(.callout)
                .foregroundStyle(.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 280, alignment: .leading)
                .padding(12)
        }
        .accessibilityLabel("기능 설명")
        .accessibilityHint(text)
    }
}
