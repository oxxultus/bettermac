import SwiftUI

struct NotchView: View {
    @ObservedObject var controller: NotchController
    @ObservedObject var model: AppModel
    @ObservedObject var look: MacLook
    @ObservedObject var photos: PhotoConversion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var systemScheme
    private var scheme: ColorScheme { look.mode.scheme ?? systemScheme }
    private var tint: Color { scheme.notchTint(look.tint) }
    @State private var gaze = EyePosition()

    private var expression: RobotEyes.Expression {
        if controller.mode == .drop { return .drop }
        if controller.selected == .conversion {
            if photos.stage == .running { return .busy }
            if photos.stage == .finished && photos.message == nil { return .happy }
        }
        return .awake
    }

    var body: some View {
        Group {
            if controller.mode == .summary {
                MenuBarView(controller: controller)
                    .padding(.top, controller.topInset)
                    .background(alignment: .top) { scheme.notchSurface.frame(height: controller.topInset) }
                    .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: 26, bottomTrailingRadius: 26))
            } else {
                quickPanel
                    .modifier(NotchSlide(glancing: controller.mode == .glance, retracting: controller.retracting,
                                         distance: controller.mode == .tools ? CGFloat(192 + (controller.grid.rows - 1) * 116) : 54))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environmentObject(model)
        .environment(\.colorScheme, scheme)
        .accentColor(tint).tint(tint)
    }

    private var quickPanel: some View {
        let resting = controller.mode == .resting
        let radius: CGFloat = resting ? 8 : 26
        let tools = controller.mode == .tools
        return VStack(spacing: 10) {
            if resting {
                Circle().fill(Color(rgb: 0x2D4668)).frame(width: 3, height: 3).padding(.top, 2)
            } else {
                header.frame(height: tools ? 42 : 32)
                if tools {
                    tiles
                    if let selected = controller.selected {
                        controls(selected)
                            .id(selected)
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }
                } else if controller.mode == .drop {
                    Label("여기에 사진 놓기 · \(controller.dragLabel)", systemImage: "square.and.arrow.down")
                        .frame(maxWidth: .infinity).frame(height: 86)
                        .background(look.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 16))
                        .overlay { RoundedRectangle(cornerRadius: 16).stroke(look.tint, style: StrokeStyle(dash: [5, 5])) }
                }
            }
        }
        .padding(.top, resting ? 0 : controller.topInset + 5)
        .padding(.horizontal, resting ? 0 : 21)
        .padding(.bottom, tools ? 29 : (resting ? 0 : 17))
        .frame(maxWidth: .infinity, alignment: .top)
        .background(scheme.notchSurface)
        .overlay {
            if scheme == .light {
                UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)
                    .strokeBorder(.black.opacity(0.14), lineWidth: 1).allowsHitTesting(false)
            }
        }
        .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius))
        .overlay {
            if resting || controller.mode == .glance {
                Button { controller.show(.tools) } label: { Color.clear.contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("BetterMac 도구 열기")
            }
        }
        .onContinuousHover { phase in
            guard controller.mode != .resting, look.eyes, !reduceMotion else { return }
            if case .active(let point) = phase {
                let middle = tools ? controller.grid.width / 2 : (controller.mode == .glance ? 150 : 196)
                gaze.move(to: CGSize(width: max(-9, min(9, (point.x - middle) / 14)),
                                     height: max(-4, min(5, (point.y - controller.topInset - 23) / 16))))
            } else { gaze.move(to: .zero) }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: controller.selected)
    }

    private var header: some View {
        ZStack {
            if look.eyes {
                TrackingEyes(position: gaze, expression: expression, size: controller.mode == .tools ? 14 : 10, tint: tint)
            } else { Text("BetterMac").font(.headline) }
            if controller.mode == .tools {
                HStack(spacing: 8) {
                    action("slider.horizontal.3", "모양과 노치") { controller.open(.appearance) }
                    action("rectangle.grid.2x2", "전체 카드 열기") { controller.show(.summary) }
                    Spacer()
                    action(controller.pinned ? "pin.fill" : "pin", controller.pinned ? "고정 해제" : "노치 고정") {
                        controller.pinned.toggle()
                    }
                    action("xmark", "노치 접기") { controller.close() }
                }
            } else if controller.mode == .glance {
                HStack {
                    if controller.grid.features.contains(.battery), model.batteryPowerState != .unknown {
                        Label("\(model.batteryLevel)%", systemImage: "battery.75percent")
                            .foregroundStyle(scheme.notchTint(model.batteryPowerState.color))
                    }
                    Spacer()
                    if controller.grid.features.contains(.turbine), let rpm = model.fans.map(\.currentRPM).max() {
                        Label(rpm.formatted(), systemImage: "fan")
                    }
                    if controller.grid.features.contains(.caffeine) && model.preventSleep { Image(systemName: "cup.and.saucer.fill") }
                }.font(.callout.weight(.medium)).monospacedDigit().foregroundStyle(.secondary)
            }
        }
    }

    private func action(_ symbol: String, _ label: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: symbol).frame(width: 30, height: 30).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(label).help(label)
    }

    private var tiles: some View {
        let grid = controller.grid
        return Grid(horizontalSpacing: 10, verticalSpacing: 10) {
            if grid.features.isEmpty {
                Button("표시할 빠른 제어 선택") { controller.open(.appearance) }
                    .frame(maxWidth: .infinity).frame(height: 106)
            } else {
                ForEach(0..<grid.rows, id: \.self) { row in
                    GridRow {
                        ForEach(grid.features.dropFirst(row * grid.columns).prefix(grid.columns)) { feature in
                            tile(feature)
                        }
                    }
                }
            }
        }.zIndex(1)
    }

    private func tile(_ feature: Feature) -> some View {
        let active = controller.selected == feature
        let info = reading(feature)
        let shape = RoundedRectangle(cornerRadius: 18)
        return Button { controller.toggle(feature) } label: {
            VStack(spacing: 9) {
                Image(systemName: info.icon).font(.title2).foregroundStyle(info.color).frame(height: 24)
                Text(feature.quickTitle).font(.callout)
                Text(info.value).font(.caption.weight(.medium)).foregroundStyle(info.color).lineLimit(1)
                    .help(info.value)
            }
            .frame(maxWidth: .infinity).frame(height: 106)
            .background(active ? tint.opacity(0.15) : Color.primary.opacity(scheme == .light ? 0.04 : 0.075), in: shape)
            .overlay { shape.strokeBorder(active ? tint.opacity(0.8) : Color.primary.opacity(0.10)) }
            .contentShape(shape)
        }.buttonStyle(NotchTileStyle())
            .accessibilityLabel("\(feature.quickTitle), \(info.value)")
            .accessibilityHint(active ? "조작 패널 접기" : "조작 패널 펼치기")
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    private func reading(_ feature: Feature) -> (icon: String, value: String, color: Color) {
        switch feature {
        case .battery:
            let level = model.batteryPowerState == .unknown ? "확인 중" : "\(model.batteryLevel)% \(model.batteryPowerStatus)"
            return ("battery.75percent", level, scheme.notchTint(model.batteryPowerState.color))
        case .turbine:
            let rpm = model.fans.map(\.currentRPM).max().map { "\($0.formatted()) RPM" } ?? "확인 중"
            return ("fan", rpm, .secondary)
        case .caffeine: return ("cup.and.saucer", model.preventSleep ? "켜짐" : "꺼짐", .secondary)
        case .display: return ("sun.max", model.displayID == 0 ? "연결 대기" : "\(Int(model.brightness.rounded()))%", .secondary)
        case .network: return ("network", model.isTestingSpeed ? "측정 중" : model.networkName, .secondary)
        case .conversion: return ("doc.badge.arrow.up", photos.stage == .empty ? "파일 선택" : "작업 보기", tint)
        default: return (feature.symbol, "열기", .secondary)
        }
    }

    @ViewBuilder private func controls(_ feature: Feature) -> some View {
        switch feature {
        case .battery:
            if model.batteryProtection && model.chargeEnforcementAvailable {
                SummaryBatteryCard(model: model, compact: false)
            } else {
                Button("볼트에서 충전 제한 설정 열기") { controller.open(feature) }.summarySurface()
            }
        case .turbine: TurbineQuickControl(model: model)
        case .caffeine: SummaryTimerCard(model: model, compact: false)
        case .display: SummaryBrightnessCard(model: model, compact: false)
        case .network: SummaryNetworkCard(model: model, compact: false)
        case .conversion:
            ConversionControls(photos: photos, compact: true)
                .padding(.horizontal, 18).frame(height: photos.message == nil ? 176 : 220)
                .background(.primary.opacity(0.07), in: RoundedRectangle(cornerRadius: 20))
        default: EmptyView()
        }
    }
}

private struct NotchTileStyle: ButtonStyle {
    @State private var hovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.accentColor.opacity(hovering ? 0.12 : 0), in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Color.accentColor.opacity(hovering ? 0.46 : 0)) }
            .opacity(configuration.isPressed ? 0.7 : 1)
            .onHover { hovering = $0 }
    }
}

// Resize the window once. Only its contents move during the hover animation.
private struct NotchSlide: ViewModifier {
    let glancing: Bool
    let retracting: Bool
    let distance: CGFloat
    @State private var visible = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .offset(y: ((glancing && !visible) || retracting) && !reduceMotion ? -distance : 0)
            .animation(reduceMotion || !glancing ? nil : .easeOut(duration: 0.22), value: visible)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.17), value: retracting)
            .onChange(of: glancing, initial: true) { _, active in visible = active }
    }
}

// Pointer events should redraw the eyes, not all live cards.
private final class EyePosition: ObservableObject {
    @Published private(set) var offset = CGSize.zero
    func move(to point: CGSize) {
        let next = CGSize(width: point.width.rounded(), height: point.height.rounded())
        if offset != next { offset = next }
    }
}

private struct TrackingEyes: View {
    @ObservedObject var position: EyePosition
    let expression: RobotEyes.Expression
    let size: CGFloat
    let tint: Color

    var body: some View {
        RobotEyes(expression: expression, size: size, offset: position.offset, tint: tint)
    }
}
