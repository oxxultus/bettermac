import SwiftUI

struct CaffeineView: View {
    var inline = false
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
        if inline {
            if showsCustomDuration { customEditor }
            else { VStack(spacing: 12) { durations } }
        } else {
            DashboardCard(title: "졸피뎀 타이머", symbol: "pills.fill", minimumHeight: 0, helpText: "시간 버튼을 누르면 즉시 시작합니다. 사용자 지정은 시·분을 직접 입력하고, 항상 켜기는 직접 끌 때까지 잠자기를 막습니다.") {
                CaffeineStatusClock(model: model)
                Divider()
                durations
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
                                Text("덮개를 닫은 상태에서 사용하려면 전원 제어를 허용하세요.")
                                if model.batteryHelperState == .requiresApproval {
                                    Button("시스템 설정에서 승인") { model.services.environment.openApprovalSettings() }
                                } else if model.services.environment.hasTeam {
                                    let installed = model.batteryHelperState == .enabled
                                    Button(installed ? "전원 제어 업데이트" : "전원 제어 연결") {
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
            .sheet(isPresented: $showsCustomDuration) { customEditor.frame(width: 420) }
        }
    }

    @ViewBuilder private var durations: some View {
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
    }

    private var customEditor: some View {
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
