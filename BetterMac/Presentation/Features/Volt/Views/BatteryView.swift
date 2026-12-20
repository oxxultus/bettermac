import SwiftUI

struct BatteryView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.colorScheme) private var scheme
    @State private var protectionHelpHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
                BatteryOverview(model: model)
                    .padding(20)
                    .background(scheme == .dark ? Color(rgb: 0x191A1E) : .white, in: RoundedRectangle(cornerRadius: 16))
                    .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(.primary.opacity(0.1)) }

                if model.chargeEnforcementAvailable {
                DashboardCard(
                    title: "충전 관리",
                    symbol: "bolt.fill",
                    minimumHeight: 150,
                    isEnabled: $model.batteryProtection,
                    helpText: "손잡이를 돌려 충전 상한을 정합니다. 아래에서 자동 방전과 재충전 기준을 조절할 수 있습니다."
                ) {
                    VStack(spacing: 14) {
                        HStack(spacing: 22) {
                            SummaryDial(value: model.chargeLimit, range: (model.allowChargeLimitsBelow80 ? 30.0 : 80.0)...100,
                                        step: 5, title: "충전 상한", symbol: "bolt", color: .accentColor, diameter: 84) {
                                model.chargeLimit = $0
                            }
                            VStack(alignment: .leading, spacing: 5) {
                                Text("충전 상한").font(.headline)
                                let resume = max(20, Int(model.chargeLimit - (model.sailingMode ? model.sailingRange : 5)))
                                Text(model.customChargeGuardsAvailable || model.sailingMode
                                     ? "\(model.displayedChargeLimit)%에서 충전을 멈추고 \(resume)% 이하에서 다시 시작합니다."
                                     : "\(model.displayedChargeLimit)%에서 충전을 멈춥니다. 재충전은 macOS가 관리합니다.")
                                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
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
                            let message = model.batteryHelperDiagnostic
                            Label(message.hasPrefix("클램쉘 방전 대기") ? "클램쉘 보호를 위해 어댑터 차단 대기 중" : message,
                                  systemImage: "laptopcomputer")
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
                        description: Text(!model.services.environment.hasTeam
                            ? "배터리 정보는 계속 표시됩니다. 충전 제어에는 팀 서명된 앱이 필요합니다."
                            : model.batteryHelperState == .enabled
                                ? "설정의 앱 관리에서 연결과 이 Mac의 충전 제어 지원 여부를 확인하세요."
                                : "설정 → 앱 관리 → 고급 관리에서 충전 제어를 다시 연결하세요.")
                    )
                    .frame(maxWidth: .infinity, minHeight: 320)
                }
        }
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
