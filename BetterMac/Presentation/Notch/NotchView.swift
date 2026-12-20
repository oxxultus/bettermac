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

    private var expression: RobotEyes.Expression {
        if controller.mode == .drop { return .drop }
        if controller.selected == .conversion {
            if photos.stage == .running { return .busy }
            if photos.stage == .finished && photos.message == nil { return .happy }
        }
        return .awake
    }

    var body: some View {
        quickPanel
            .modifier(NotchSlide(glancing: controller.mode == .glance, retracting: controller.retracting,
                                 distance: controller.mode == .tools ? CGFloat(192 + (controller.grid.rows - 1) * 116) : 54))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .environmentObject(model)
            .environmentObject(controller)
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
                        VStack(spacing: 0) {
                            controls(selected)
                            NotchDisclosure(feature: selected, photos: photos)
                        }
                        .id(selected)
                        .transition(.identity)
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
        .padding(.bottom, tools ? (controller.selected == nil ? 29 : 9) : (resting ? 0 : 17))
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
        // Only the lower edge is animated. The controls, hit targets and existing rows keep their final coordinates.
        .mask(alignment: .top) {
            if tools {
                UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)
                    .frame(height: controller.toolsHeight)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: controller.toolsHeight)
            } else { Rectangle() }
        }
    }

    @ViewBuilder private var face: some View {
        if look.eyes {
            TrackingEyes(position: controller.eyes, expression: expression, size: controller.mode == .tools ? 14 : 10, tint: tint)
        } else { Text("BetterMac").font(.headline) }
    }

    private var header: some View {
        ZStack {
            if controller.mode == .tools {
                Button { controller.open(.overview) } label: {
                    face.frame(width: 100, height: 42).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel("BetterMac 개요 열기").help("BetterMac 개요 열기")
            } else { face }
            if controller.mode == .tools {
                HStack(spacing: 8) {
                    action("slider.horizontal.3", "모양과 노치") { controller.open(.appearance) }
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
        return Button { controller.toggle(feature) } label: {
            NotchTile(feature: feature, photos: photos, selected: active)
        }.buttonStyle(NotchTileStyle())
            .accessibilityHint(active ? "조작 패널 접기" : "조작 패널 펼치기")
            .accessibilityAddTraits(active ? .isSelected : [])
    }

    @ViewBuilder private func controls(_ feature: Feature) -> some View {
        let compact = controller.grid.width < 460
        switch feature {
        case .battery:
            if model.batteryProtection && model.chargeEnforcementAvailable {
                SummaryBatteryCard(model: model, compact: compact)
            } else {
                Button("볼트에서 충전 제한 설정 열기") { controller.open(feature) }.summarySurface()
            }
        case .turbine: TurbineQuickControl(model: model, compact: compact)
        case .caffeine: SummaryTimerCard(model: model, compact: compact)
        case .display: SummaryBrightnessCard(model: model, compact: compact)
        case .network: SummaryNetworkCard(model: model, compact: compact)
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

private struct TrackingEyes: View {
    @ObservedObject var position: EyePosition
    let expression: RobotEyes.Expression
    let size: CGFloat
    let tint: Color

    var body: some View {
        RobotEyes(expression: expression, size: size, offset: position.offset, tint: tint)
            .animation(.easeOut(duration: 0.085), value: position.offset)
    }
}
