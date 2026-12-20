import BetterMacDomain
import SwiftUI

private struct UpdateCard: View {
    @ObservedObject private var updates = AppUpdates.shared

    var body: some View {
        DashboardCard(title: "앱 업데이트", symbol: "arrow.triangle.2.circlepath", minimumHeight: 0,
                      helpText: "GitHub 공개 릴리스에서 서명된 업데이트를 확인합니다. 설치를 선택하면 앱을 교체하고 다시 엽니다. 앱을 다시 열면 필요한 헬퍼 업데이트를 함께 진행합니다.") {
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

private struct HelperManagerCard: View {
    @ObservedObject var model: AppModel
    @State private var removing = false
    @State private var migrating = false

    var body: some View {
        DashboardCard(title: "헬퍼 관리", symbol: "shield.lefthalf.filled", minimumHeight: 0,
                      helpText: "첫 실행 시 필요한 헬퍼를 등록합니다. macOS에서 관리자 승인을 요청할 수 있습니다. 앱이 업데이트되면 변경된 헬퍼를 함께 확인합니다.") {
            ForEach(model.supportedHelpers, id: \.self) { helper in
                let state = model.helperState(helper)
                let battery = helper == .battery
                let connected = battery ? model.batteryHelperResponsive : model.fanHelperResponsive
                let outdated = battery ? model.batteryHelperUpdateAvailable : model.fanHelperUpdateAvailable
                HStack(spacing: 10) {
                    Image(systemName: battery ? "battery.75percent" : "fan.fill")
                        .foregroundStyle(battery ? .green : .teal).frame(width: 24)
                    Text(helper.title).fontWeight(.medium)
                    if state == .enabled { Text(model.services.environment.isLegacy(helper) ? "기존 설치" : "앱 내장").foregroundStyle(.secondary) }
                    Spacer()
                    if state != .enabled { Text(state.label).foregroundStyle(.secondary) }
                    else if outdated { Text("업데이트 필요").foregroundStyle(.orange) }
                    else if connected { Label("연결됨", systemImage: "checkmark.circle").foregroundStyle(.secondary) }
                    else { Text("연결 미확인").foregroundStyle(.secondary) }
                }
            }
            Divider()
            if !model.services.environment.canManage {
                Text("서명된 앱을 응용 프로그램 폴더에서 실행하면 헬퍼를 관리할 수 있습니다.").font(.callout)
            } else {
                HStack {
                    if model.needsApproval {
                        Button("시스템 설정에서 승인") { model.services.environment.openApprovalSettings() }
                    }
                    if model.helpersNeedUpdate || model.supportedHelpers.contains(where: { model.helperState($0) == .notInstalled }) {
                        Button("설치 및 업데이트") { model.manageHelpers(.setup) }
                            .buttonStyle(.borderedProminent)
                    }
                    if model.supportedHelpers.contains(where: { model.services.environment.isLegacy($0) }) {
                        Button("앱에 통합…") { migrating = true }
                    }
                    Spacer(minLength: 4)
                    Button("BetterMac 제거…", role: .destructive) { removing = true }
                }
                .disabled(model.helperBusy)
                Text("제거 시 충전과 팬을 macOS 제어로 되돌리고 헬퍼를 해제한 뒤 앱을 휴지통으로 옮깁니다.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .alert("기존 헬퍼를 앱에 통합할까요?", isPresented: $migrating) {
            Button("취소", role: .cancel) {}
            Button("통합") { model.manageHelpers(.migrate) }
        } message: {
            Text("충전과 팬을 자동 제어로 복구한 뒤 기존 설치를 지우고 내장 헬퍼를 등록합니다. macOS에서 다시 승인할 때까지 제어가 중단될 수 있습니다. 저장한 설정은 유지됩니다.")
        }
        .alert("BetterMac을 휴지통으로 옮길까요?", isPresented: $removing) {
            Button("취소", role: .cancel) {}
            Button("헬퍼와 앱 제거", role: .destructive) { model.manageHelpers(.remove) }
        } message: {
            Text("타이머를 중지하고 충전·팬 제어와 로그인 항목을 해제합니다. 헬퍼 제거에 실패하면 앱은 남습니다. 개인 설정과 디스플레이 등록은 유지됩니다.")
        }
    }
}

struct AppSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var document: LegalDocument?

    var body: some View {
        VStack(spacing: 16) {
            UpdateCard()
            HelperManagerCard(model: model)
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
