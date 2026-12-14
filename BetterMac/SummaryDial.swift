import AppKit
import SwiftUI

private struct SummarySurface: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        content
            .padding(.horizontal, 15)
            .padding(.vertical, 13)
            .frame(maxWidth: .infinity)
            .frame(height: 176)
            .background(scheme == .light ? Color.white : Color(nsColor: .controlBackgroundColor), in: shape)
            .overlay { shape.strokeBorder(Color.primary.opacity(contrast == .increased ? 0.34 : 0.115), lineWidth: 0.8) }
    }
}

extension View {
    func summarySurface() -> some View { modifier(SummarySurface()) }
}

struct SummaryHeading: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @State private var hovered = false
    let item: MenuBarItem
    let title: String
    let color: Color

    var body: some View {
        Button {
            model.selectedFeature = item.feature
            NSApp.activate(ignoringOtherApps: true)
            openWindow(id: "settings")
        } label: {
            HStack(spacing: 6) {
                Image(systemName: item.symbol).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(color).frame(width: 17)
                Text(title).font(.system(size: 13, weight: .semibold))
                    .underline(hovered).lineLimit(1).fixedSize()
            }
            .frame(height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help("\(item.feature.title) 열기")
        .accessibilityLabel("\(title) 세부 설정 열기")
    }
}

struct SummarySpinningFan: View {
    let rpm: Int
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @State private var start = Date()
    @State private var phase = 0.0
    @State private var visible = false

    private func rotation(_ speed: Int, at time: Date) -> Double {
        guard speed > 0 else { return phase }
        let duration = min(3, max(0.8, 3000 / Double(speed)))
        return (phase + time.timeIntervalSince(start) * 360 / duration).truncatingRemainder(dividingBy: 360)
    }

    var body: some View {
        let animate = visible && enabled && !reduceMotion && rpm > 0
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !animate)) { context in
            Image(systemName: "fan.fill").resizable().scaledToFit()
                .rotationEffect(.degrees(animate ? rotation(rpm, at: context.date) : 0))
        }
        .onChange(of: rpm) { old, _ in
            let now = Date()
            phase = rotation(old, at: now)
            start = now
        }
        .onAppear { start = Date(); visible = true }
        .onDisappear { visible = false }
        .accessibilityHidden(true)
    }
}

struct SummaryDial: View {
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let title: String
    let symbol: String
    let color: Color
    var diameter: CGFloat = 88
    var valueColor: Color? = nil
    let commit: (Double) -> Void
    @State private var draft = 0.0
    @State private var editing = false
    @State private var pending: Task<Void, Never>?
    @Environment(\.isEnabled) private var enabled
    @FocusState private var hasKeyboardFocus: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var reveal = 0.0

    private var shown: Double { editing ? draft : value }
    private var fraction: Double { min(max((shown - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1) }
    private var visibleFraction: Double { fraction * (editing || reduceMotion ? 1 : reveal) }

    var body: some View {
        let angle = (135 + visibleFraction * 270) * .pi / 180
        let track = Circle().trim(from: 0, to: 0.75)
        ZStack {
            track.stroke(.primary.opacity(0.09), style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle().trim(from: 0, to: visibleFraction * 0.75)
                .stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle().inset(by: 8).trim(from: 0, to: 0.75)
                .stroke(.secondary.opacity(0.52), style: StrokeStyle(lineWidth: 2.6, dash: [1, (diameter - 16) * .pi / 32 - 1]))
                .rotationEffect(.degrees(135))
            Circle().fill(.white)
                .frame(width: 12, height: 12)
                .overlay { Circle().strokeBorder(color, lineWidth: 2.5) }
                .shadow(color: .black.opacity(0.18), radius: 1.5, y: 1)
                .offset(x: diameter / 2 * cos(angle), y: diameter / 2 * sin(angle))
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text("\(Int(shown.rounded()))").font(.system(size: diameter * 0.275, weight: .semibold, design: .rounded))
                Text("%").font(.system(size: diameter * 0.14, weight: .medium, design: .rounded))
                    .foregroundStyle(valueColor ?? .secondary)
            }
            .monospacedDigit()
            .foregroundStyle(valueColor ?? .primary)
            .offset(y: -1)
            Image(systemName: symbol).font(.system(size: 14, weight: .semibold))
                .foregroundStyle(color).offset(y: diameter * 0.38)
            DialInput(value: shown, range: range, step: step, enabled: enabled) { next, finished, scroll in
                draft = next
                editing = true
                pending?.cancel()
                pending = nil
                if finished && !scroll {
                    commit(next)
                    editing = false
                } else if finished {
                    pending = Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(120))
                        guard !Task.isCancelled else { return }
                        commit(next)
                        editing = false
                    }
                }
            }
            .accessibilityHidden(true)
        }
        .frame(width: diameter, height: diameter)
        .padding(7)
        .overlay { if hasKeyboardFocus { Circle().strokeBorder(Color.accentColor, lineWidth: 1.5) } }
        .opacity(enabled ? 1 : 0.5)
        .focusable(enabled)
        .focused($hasKeyboardFocus)
        .focusEffectDisabled()
        .onKeyPress(.upArrow) { adjust(step); return .handled }
        .onKeyPress(.downArrow) { adjust(-step); return .handled }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue("\(Int(shown.rounded()))%")
        .accessibilityHint("원형으로 드래그하거나 Option 키를 누른 채 스크롤하여 조절합니다.")
        .accessibilityAdjustableAction { direction in adjust(direction == .increment ? step : -step) }
        .help("\(title) · 원형 드래그 · Option + 스크롤 · 위/아래 방향키")
        .onAppear { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.4)) { reveal = 1 } }
        .onDisappear {
            pending?.cancel()
            if enabled && editing && pending != nil { commit(draft) }
            editing = false
            reveal = 0
        }
        .onChange(of: enabled) { _, active in
            if !active { pending?.cancel(); editing = false }
        }
    }

    private func adjust(_ delta: Double) {
        guard enabled else { return }
        let next = min(max(shown + delta, range.lowerBound), range.upperBound)
        pending?.cancel()
        editing = false
        commit(next)
    }
}

private struct DialInput: NSViewRepresentable {
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let enabled: Bool
    let change: (Double, Bool, Bool) -> Void

    func makeNSView(context: Context) -> InputView { InputView() }
    func updateNSView(_ view: InputView, context: Context) {
        view.value = value; view.range = range; view.step = step
        view.enabled = enabled; view.change = change
    }

    final class InputView: NSView {
        var value = 0.0
        var range = 0.0...100.0
        var step = 1.0
        var enabled = true
        private var previousAngle: Double?
        private var dragSweep = 0.0
        var change: (Double, Bool, Bool) -> Void = { _, _, _ in }
        private var scrollRemainder = 0.0
        override var isFlipped: Bool { true }

        override func mouseDown(with event: NSEvent) {
            guard enabled else { return }
            previousAngle = nil
            drag(event, finished: false)
        }
        override func mouseDragged(with event: NSEvent) {
            drag(event, finished: false)
        }
        override func mouseUp(with event: NSEvent) {
            drag(event, finished: true)
            previousAngle = nil
        }
        private func drag(_ event: NSEvent, finished: Bool) {
            guard enabled else { return }
            let point = convert(event.locationInWindow, from: nil)
            guard hypot(point.x - bounds.midX, point.y - bounds.midY) > 20 else {
                if finished && previousAngle != nil { change(value, true, false) }
                return
            }
            let angle = atan2(point.y - bounds.midY, point.x - bounds.midX) * 180 / .pi
            if let previousAngle {
                // Unwrap the pointer angle; crossing the bottom gap must not jump max → min.
                var delta = angle - previousAngle
                if delta > 180 { delta -= 360 }
                if delta < -180 { delta += 360 }
                dragSweep = min(270, max(0, dragSweep + delta))
            } else {
                let sweep = (angle - 135 + 360).truncatingRemainder(dividingBy: 360)
                dragSweep = sweep <= 270 ? sweep : (sweep < 315 ? 270 : 0)
            }
            previousAngle = angle
            let ratio = dragSweep / 270
            set(range.lowerBound + ratio * (range.upperBound - range.lowerBound), finished: finished)
        }
        override func scrollWheel(with event: NSEvent) {
            if !enabled || (enclosingScrollView != nil && !event.modifierFlags.contains(.option)) {
                super.scrollWheel(with: event)
                return
            }
            guard event.momentumPhase.isEmpty else { return }
            if event.phase == .began { scrollRemainder = 0 }
            scrollRemainder += Double(event.scrollingDeltaY)
            let threshold = event.hasPreciseScrollingDeltas ? 8.0 : 1.0
            let ticks = (scrollRemainder / threshold).rounded(.towardZero)
            guard ticks != 0 else { return }
            scrollRemainder -= ticks * threshold
            set(value + ticks * step, finished: true, scroll: true)
        }
        private func set(_ next: Double, finished: Bool, scroll: Bool = false) {
            value = min(max((next / step).rounded() * step, range.lowerBound), range.upperBound)
            change(value, finished, scroll)
        }
    }
}

struct SummaryDeviceCard: View {
    @ObservedObject var model: AppModel
    let item: MenuBarItem
    let compact: Bool

    private var audio: Bool { item == .volume }
    private var color: Color { audio ? .blue : .orange }
    private var title: String { audio ? "음량" : "밝기" }
    private var value: Double { audio ? model.volume : model.brightness }
    private var offline: Bool { audio ? model.audioDeviceID == 0 : model.displayID == 0 }
    private var symbol: String {
        if !audio { return "sun.max.fill" }
        if model.mute || value == 0 { return "speaker.slash.fill" }
        return value < 50 ? "speaker.wave.1.fill" : "speaker.wave.3.fill"
    }

    private func setValue(_ value: Double) {
        if audio { model.setVolume(value) }
        else { model.setDisplayBrightness(displayID: model.displayID, percent: value) }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                SummaryHeading(item: item, title: title, color: color)
                Spacer()
                if audio {
                    Button { model.setMuted(!model.mute) } label: {
                        Text(model.mute ? "음소거 해제" : "음소거")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(model.mute ? Color.accentColor : .secondary)
                            .padding(.horizontal, 8).frame(height: 22)
                            .background(.primary.opacity(0.055), in: Capsule())
                    }
                    .buttonStyle(.plain).disabled(offline)
                } else if model.refreshRate > 0 && !offline {
                    Text("\(model.refreshRate) Hz").font(.caption).foregroundStyle(.secondary).monospacedDigit()
                }
            }
            if compact {
                dial
                deviceSelector
            } else {
                HStack(spacing: 18) {
                    dial
                    VStack(alignment: .leading, spacing: 9) {
                        Text(audio ? "출력 장치" : "디스플레이").font(.caption).foregroundStyle(.secondary)
                        deviceSelector
                        if !offline {
                            Text(audio ? (model.mute ? "음소거 중" : "출력 음량 \(Int(value))%") : model.resolution)
                                .font(.callout).monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(maxHeight: .infinity)
            }
        }
        .summarySurface()
    }

    private var dial: some View {
        HStack(spacing: 8) {
            stepButton(-5)
            SummaryDial(value: value, range: 0...100, step: 1, title: title, symbol: symbol,
                        color: color, diameter: compact ? 88 : 102, commit: setValue)
                .id(audio ? model.audioDeviceID : model.displayID)
            stepButton(5)
        }
        .disabled(offline || (audio && model.mute))
        .frame(maxWidth: compact ? .infinity : nil, maxHeight: .infinity)
    }

    private func stepButton(_ delta: Double) -> some View {
        Button { setValue(min(100, max(0, value + delta))) } label: {
            Image(systemName: delta < 0 ? "minus" : "plus").font(.system(size: 11, weight: .semibold))
                .frame(width: 26, height: 26)
                .background(.primary.opacity(0.055), in: Circle()).contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(delta < 0 ? value <= 0 : value >= 100)
        .accessibilityLabel("\(title) 5% \(delta < 0 ? "낮추기" : "높이기")")
    }

    @ViewBuilder private var deviceSelector: some View {
        let name = audio ? model.audioDeviceName : model.displays.first(where: { $0.displayID == model.displayID })?.name ?? model.displayName
        let canSelect = audio ? model.audioDevices.count > 1 : model.displays.count > 1
        let label = HStack(spacing: 5) {
            Image(systemName: audio ? "hifispeaker" : "display")
            Text(offline ? (audio ? "출력 장치 없음" : "디스플레이 없음") : name)
                .lineLimit(1).truncationMode(.middle)
        }
        .font(.system(size: compact ? 11 : 13, weight: .medium))
        .foregroundStyle(.secondary)
        .frame(maxWidth: .infinity, minHeight: 24, alignment: compact ? .center : .leading)
        .contentShape(Rectangle())
        if canSelect {
            Menu {
                if audio {
                    Picker("출력 장치", selection: Binding(get: { model.audioDeviceID }, set: model.setOutputDevice)) {
                        ForEach(model.audioDevices) { Text($0.name).tag($0.id) }
                    }.pickerStyle(.inline)
                } else {
                    Picker("디스플레이", selection: Binding(get: { model.displayID }, set: model.selectDisplay)) {
                        ForEach(model.displays) { Text($0.name).tag($0.displayID) }
                    }.pickerStyle(.inline)
                }
            } label: { label }
            .menuStyle(.borderlessButton).menuIndicator(.visible)
            .controlSize(.small)
            .frame(minHeight: 23).padding(.horizontal, 8)
            .background(.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
            .help(name).accessibilityLabel(audio ? "출력 장치 선택" : "디스플레이 선택").accessibilityValue(name)
        } else { label.help(name) }
    }
}

struct SummaryBatteryCard: View {
    @ObservedObject var model: AppModel
    let compact: Bool
    @Environment(\.colorScheme) private var colorScheme
    private var color: Color { model.batteryPowerState.color }
    private var valueColor: Color {
        // Darken system colors only for text on white cards.
        guard colorScheme == .light, let ink = NSColor(color).blended(withFraction: 0.22, of: .black) else { return color }
        return Color(nsColor: ink)
    }
    private var hasReading: Bool { model.batteryState != "알 수 없음" && model.batteryState != "확인 중" }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                SummaryHeading(item: .chargeLimit, title: "배터리", color: color)
                Spacer()
                if let temperature = model.batteryTemperature {
                    Label(String(format: "%.1f°C", temperature), systemImage: "thermometer.medium")
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            HStack(spacing: compact ? 6 : 20) {
                VStack(alignment: .leading, spacing: compact ? 5 : 9) {
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .firstTextBaseline, spacing: 12) { readings }.fixedSize()
                        VStack(alignment: .leading, spacing: 4) { readings }
                    }
                    if hasReading { batteryScale }
                    if !compact {
                        Text(observation)
                            .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            .help(model.batteryLimitObservation.message ?? observation)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !compact { Divider().frame(height: 90) }
                VStack(spacing: 0) {
                    SummaryDial(value: model.chargeLimit, range: (model.allowChargeLimitsBelow80 ? 30.0 : 80.0)...100,
                                step: 5, title: "충전 상한", symbol: "bolt.fill", color: color,
                                diameter: compact ? 74 : 92, valueColor: valueColor) { model.chargeLimit = $0 }
                        .disabled(model.batteryFeatureTransitioning || model.batteryHelperUpdateInProgress || model.batteryHelperUpdateAvailable)
                    Text("충전 상한").font(.caption.weight(.medium)).foregroundStyle(.secondary)
                }
                .frame(width: compact ? 88 : 120)
            }
            .frame(maxHeight: .infinity)
        }
        .summarySurface()
    }

    @ViewBuilder private var readings: some View {
        Text(hasReading ? "\(model.batteryLevel)%" : "—")
            .font(.system(size: compact ? 29 : 37, weight: .semibold, design: .rounded))
            .foregroundStyle(valueColor)
            .monospacedDigit().accessibilityLabel(hasReading ? "현재 잔량 \(model.batteryLevel)%" : "잔량 확인 중")
        Text(compactStatus).font(compact ? .caption : .callout).foregroundStyle(.secondary)
            .accessibilityLabel(model.batteryPowerStatus + " · " + observation)
            .help(model.batteryLimitObservation.message ?? model.batteryPowerStatus)
    }

    private var compactStatus: String {
        if model.batteryPowerState == .automatic { return model.batteryPowerStatus }
        if compact {
            switch model.batteryLimitObservation.state {
            case .systemGauging: return "보정 중"
            case .aboveLimit: return "상한 초과"
            default: break
            }
        }
        return model.batteryPowerStatus
    }

    private var batteryScale: some View {
        Canvas { context, size in
            let segments = compact ? 14 : 32
            let step = size.width / CGFloat(segments)
            for index in 0..<segments {
                let rect = CGRect(x: CGFloat(index) * step, y: 3, width: max(1, step - 2), height: size.height - 6)
                let charged = index < Int((Double(segments * model.batteryLevel) / 100).rounded())
                context.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(charged ? color : .secondary.opacity(0.18)))
            }
            let limit = min(size.width - 1, max(1, size.width * model.chargeLimit / 100))
            context.fill(Path(roundedRect: CGRect(x: limit - 1, y: 0, width: 2, height: size.height), cornerRadius: 1),
                         with: .color(.primary))
        }
        .frame(height: compact ? 16 : 22)
        .help("현재 잔량 \(model.batteryLevel)% · 설정 상한 \(Int(model.chargeLimit))%")
        .accessibilityHidden(true)
    }

    private var observation: String {
        if model.batteryHelperUpdateAvailable { return "헬퍼 업데이트 필요" }
        if model.batteryPowerState == .automatic { return "목표 \(Int(model.chargeLimit))%에서 어댑터 복구" }
        switch model.batteryLimitObservation.state {
        case .systemGauging: return model.autoDischarge ? "macOS 잔량 보정 중 · 자동 방전 대기" : "macOS 잔량 보정 중 · 임시 목표 100%"
        case .aboveLimit: return "상한 초과 · 현재 충전 중지"
        case .observed: return "상한 부근에서 충전 중지 관측됨"
        case .waiting: return "충전 중지 확인 중"
        case .delayed: return "충전 중지 확인 지연 · 설정 유지 중"
        case .belowLimit: return "설정 상한에 도달하면 충전 상태를 확인합니다"
        case .idle, .unavailable: return "설정 상한 \(Int(model.chargeLimit))%"
        }
    }
}
