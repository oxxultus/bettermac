import BetterMacDomain
import SwiftUI

private struct UpdateCard: View {
    @ObservedObject private var updates = AppUpdates.shared

    var body: some View {
        DashboardCard(title: "앱 업데이트", symbol: "arrow.triangle.2.circlepath", minimumHeight: 0,
                      helpText: "GitHub 공개 릴리스에서 서명된 업데이트를 확인합니다. 설치를 선택하면 앱을 교체하고 다시 엽니다. 내장 제어 기능도 함께 업데이트됩니다.") {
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

private struct AppManagementCard: View {
    @ObservedObject var model: AppModel
    @State private var removing = false

    var body: some View {
        DashboardCard(title: "앱 관리", symbol: "shield.lefthalf.filled", minimumHeight: 0) {
            if !model.services.environment.canManage {
                Text("서명된 BetterMac을 응용 프로그램 폴더에서 실행해 주세요.").foregroundStyle(.secondary)
            } else {
                if model.needsApproval {
                    HStack {
                        Text("충전과 팬을 제어하려면 백그라운드 실행을 허용하세요.")
                        Spacer()
                        Button("시스템 설정에서 승인") { model.services.environment.openApprovalSettings() }
                            .buttonStyle(.borderedProminent)
                    }
                } else if !model.helpersToIntegrate.isEmpty || model.helpersNeedUpdate {
                    HStack {
                        Text("제어 기능 업데이트를 마치려면 관리자 승인이 필요할 수 있습니다.")
                        Spacer()
                        Button("업데이트 계속") { model.manageHelpers(.setup) }
                    }
                }
                if !model.supportedHelpers.isEmpty {
                    DisclosureGroup("고급 관리") {
                        ForEach(model.supportedHelpers, id: \.self) { helper in
                            HelperStatusRow(model: model, battery: helper == .battery)
                        }
                        .padding(.top, 6)
                    }
                }
                HStack(spacing: 16) {
                    Text("제거하면 충전과 팬 제어를 macOS에 돌려주고 앱을 휴지통으로 옮깁니다.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button("BetterMac 제거…", role: .destructive) { removing = true }
                }
            }
        }
        .disabled(model.helperBusy)
        .alert("BetterMac을 휴지통으로 옮길까요?", isPresented: $removing) {
            Button("취소", role: .cancel) {}
            Button("BetterMac 제거", role: .destructive) { model.manageHelpers(.remove) }
        } message: {
            Text("타이머를 중지하고 충전·팬 제어와 로그인 항목을 해제합니다. 헬퍼 제거에 실패하면 앱은 남습니다. 개인 설정과 디스플레이 등록은 유지됩니다.")
        }
    }
}

struct AppSettingsView: View {
    @EnvironmentObject private var model: AppModel
    @State private var document: LegalDocument?
    @State private var guide = false
    @ObservedObject private var look = MacLook.shared

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("기능을 하나씩 살펴보고 설정할 수 있습니다.").foregroundStyle(.secondary)
                Spacer()
                Button("기능 안내 다시 보기") { guide = true }
            }
            .sheet(isPresented: $guide) { SetupGuide().environmentObject(model) }
            FeatureManagementCard()
            UpdateCard()
            AppManagementCard(model: model)
            DashboardCard(title: "앱 실행", symbol: "power", minimumHeight: 0, helpText: "노치를 끄면 앱을 다시 열 수 있도록 Dock에 BetterMac을 표시합니다.") {
                Toggle("로그인할 때 BetterMac 열기", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                Toggle("노치 사용 중 Dock 아이콘 숨기기", isOn: Binding(
                    get: { look.notch && model.hideDockIcon },
                    set: { model.hideDockIcon = $0 }
                )).disabled(!look.notch)
                if !look.notch {
                    Text("노치가 꺼져 있어 Dock에 BetterMac이 표시됩니다.").foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button("BetterMac 종료") { NSApp.terminate(nil) }
                        .disabled(model.helperBatchStage != nil)
                }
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
