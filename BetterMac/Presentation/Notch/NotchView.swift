import SwiftUI

struct NotchView: View {
    @ObservedObject var controller: NotchController
    @ObservedObject var model: AppModel
    @ObservedObject var look: MacLook
    @ObservedObject var photos: PhotoConversion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var gaze: CGSize = .zero

    private var expression: RobotEyes.Expression {
        if controller.mode == .drop { return .drop }
        if controller.mode == .convert {
            if photos.stage == .running { return .busy }
            if photos.stage == .finished && photos.message == nil { return .happy }
        }
        return .awake
    }

    var body: some View {
        let resting = controller.mode == .resting
        let radius: CGFloat = resting ? 8 : 26
        ZStack(alignment: .top) {
            if resting {
                Circle().fill(Color(rgb: 0x2D4668)).frame(width: 3, height: 3).padding(.top, 2)
            } else {
                VStack(spacing: 10) {
                    ZStack {
                        if look.eyes {
                            RobotEyes(expression: expression, size: controller.mode == .tools ? 14 : 10, offset: gaze, tint: look.tint)
                        } else { Text("BetterMac").font(.headline) }
                        if controller.mode == .tools {
                            HStack {
                                action("slider.horizontal.3", "모양과 노치") { controller.open(.appearance) }
                                Spacer()
                                action(controller.pinned ? "pin.fill" : "pin", "고정 전환") { controller.pinned.toggle() }
                            }
                        } else if controller.mode == .convert {
                            HStack {
                                action(photos.stage == .running ? "minus" : "chevron.left", "도구로 돌아가기") { controller.show(.tools) }
                                Spacer()
                                action("xmark", "접기") { controller.close() }
                            }
                        }
                    }.frame(height: controller.mode == .tools ? 42 : 32)
                    switch controller.mode {
                    case .tools: tools
                    case .convert: ConversionControls(photos: photos, compact: true)
                    case .drop:
                        HStack(spacing: 12) {
                            Image(systemName: "square.and.arrow.down").font(.title).foregroundStyle(.tint)
                            VStack(alignment: .leading, spacing: 6) {
                                Text("여기에 사진 놓기").font(.headline)
                                Text(controller.dragLabel).font(.callout).foregroundStyle(.secondary)
                            }
                        }.frame(maxWidth: .infinity).frame(height: 86)
                            .background(look.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 16))
                            .overlay { RoundedRectangle(cornerRadius: 16).stroke(look.tint, style: StrokeStyle(dash: [5, 5])) }
                    default: EmptyView()
                    }
                }
                .padding(.top, controller.topInset + 5).padding(.horizontal, 21)
                .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(rgb: 0x040406), in: UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius))
        .overlay {
            if resting || controller.mode == .glance {
                Button { controller.show(.tools) } label: { Color.clear.contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("BetterMac 도구 열기")
            }
        }
        .onContinuousHover { phase in
            guard controller.mode != .resting, look.eyes, !reduceMotion else { return }
            if case .active(let point) = phase {
                let middle: CGFloat = controller.mode == .glance ? 110 : controller.mode == .tools ? 261 : 231
                gaze = CGSize(width: max(-9, min(9, (point.x - middle) / 14)),
                              height: max(-4, min(5, (point.y - controller.topInset - 23) / 16)))
            } else { gaze = .zero }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: controller.mode)
        .environment(\.colorScheme, .dark).accentColor(look.tint).tint(look.tint)
    }

    private func action(_ symbol: String, _ label: String, _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: symbol).frame(width: 30, height: 30).contentShape(Rectangle())
        }.buttonStyle(.plain).foregroundStyle(.secondary).accessibilityLabel(label).help(label)
    }

    private var tools: some View {
        HStack(spacing: 10) {
            if model.isFeatureEnabled(.battery) {
                tile("battery.75percent", "배터리", "\(model.batteryLevel)% \(model.batteryPowerStatus)", model.batteryPowerState.color) { controller.open(.battery) }
            }
            if model.isFeatureEnabled(.turbine) {
                tile("fan", "터빈", model.fans.map(\.currentRPM).max().map { "\($0.formatted()) RPM" } ?? "확인 중") { controller.open(.turbine) }
            }
            if model.isFeatureEnabled(.caffeine) {
                tile("cup.and.saucer", "잠자기 방지", model.preventSleep ? "켜짐" : "꺼짐") { controller.open(.caffeine) }
            }
            if model.isFeatureEnabled(.conversion) {
                tile("doc.badge.arrow.up", "파일 변환", photos.stage == .empty ? "파일 선택" : "작업 보기", look.tint) {
                    controller.show(.convert)
                    if photos.stage == .empty { photos.choose() }
                }
            }
            if ![Feature.battery, .turbine, .caffeine, .conversion].contains(where: model.isFeatureEnabled) {
                tile("slider.horizontal.3", "기능 관리", "일반 설정 열기") { controller.open(.appSettings) }
            }
        }
    }

    private func tile(_ symbol: String, _ title: String, _ value: String, _ color: Color = .secondary,
                      action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 9) {
                Image(systemName: symbol).font(.title2).foregroundStyle(color).frame(height: 24)
                Text(title).font(.callout)
                Text(value).font(.caption.weight(.medium)).foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.86)
            }
            .frame(maxWidth: .infinity).frame(height: 106)
            .background(Color.white.opacity(0.075), in: RoundedRectangle(cornerRadius: 18))
            .overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(.white.opacity(0.10)) }
            .contentShape(Rectangle())
        }.buttonStyle(NotchTileStyle())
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
