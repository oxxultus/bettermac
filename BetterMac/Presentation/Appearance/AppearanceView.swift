import SwiftUI

struct RobotEyes: View {
    @Environment(\.colorScheme) private var scheme
    enum Expression { case awake, drop, busy, happy }
    let expression: Expression
    var size: CGFloat = 14
    var offset: CGSize = .zero
    var tint: Color = Color(rgb: 0x88CCFF)
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: size * 1.45) {
            ForEach(0..<2) { i in
                if expression == .happy {
                    Circle().trim(from: 0.5, to: 1).stroke(Color.primary, style: StrokeStyle(lineWidth: size * 0.34, lineCap: .round))
                        .frame(width: size * 1.25, height: size * 1.25).offset(y: size * 0.34)
                } else {
                    Capsule().fill(LinearGradient(colors: [.primary, .primary, tint], startPoint: .top, endPoint: .bottom))
                        .frame(width: size, height: size * (expression == .busy ? 0.28 : expression == .drop ? 1 : 1.95))
                        .offset(y: expression == .awake && !reduceMotion ? (i == 0 ? 2 : -2) : 0)
                }
            }
        }
        .frame(height: size * 2.25)
        .offset(reduceMotion ? .zero : offset)
        .shadow(color: tint.opacity(scheme == .light ? 0.2 : 0.8), radius: size * 0.4)
        .shadow(color: tint.opacity(scheme == .light ? 0.12 : 0.45), radius: size)
        .accessibilityHidden(true)
    }
}

private struct NotchPreview: View {
    @Environment(\.colorScheme) private var scheme
    @ObservedObject var look: MacLook
    @State private var offset = CGSize.zero
    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .top) {
                Canvas { context, size in
                    let w = size.width, h = size.height
                    for (index, hex) in [0x4E649D, 0x7D98D7, 0xB7D2FF, 0x354D92, 0x222E5A].enumerated() {
                        let y = h * (0.14 + Double(index) * 0.1)
                        var path = Path()
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addCurve(to: CGPoint(x: w, y: y - h * 0.12),
                                      control1: CGPoint(x: w * 0.39, y: y + h * 0.18),
                                      control2: CGPoint(x: w * 0.37, y: h * 1.7))
                        path.addLine(to: CGPoint(x: w, y: h))
                        path.addLine(to: CGPoint(x: 0, y: h))
                        path.closeSubpath()
                        context.fill(path, with: .linearGradient(Gradient(colors: [Color(rgb: hex), Color(rgb: hex).opacity(0.54)]),
                                                                  startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
                    }
                }
                .background(LinearGradient(colors: [Color(rgb: 0x18223B), Color(rgb: 0x819CD1)], startPoint: .top, endPoint: .bottom))
                LinearGradient(colors: [.clear, .black.opacity(0.32)], startPoint: .center, endPoint: .bottom)
                if look.notch {
                    VStack(spacing: 7) {
                        Circle().fill(Color(rgb: 0x142037)).frame(width: 7, height: 7)
                        if look.eyes { RobotEyes(expression: .awake, size: 13, offset: offset, tint: scheme.notchTint(look.tint)) }
                    }
                    .frame(width: 182, height: look.eyes ? 81 : 25)
                    .background(scheme.notchSurface, in: UnevenRoundedRectangle(bottomLeadingRadius: 20, bottomTrailingRadius: 20))
                    .shadow(color: .black.opacity(0.38), radius: 10, y: 5)
                }
                Text(!look.notch ? "노치가 꺼져 있습니다" : look.eyes ? "마우스를 올리면 눈이 나타납니다" : "화면 상단을 클릭해 도구를 여세요")
                    .foregroundStyle(.white).font(.callout.weight(.semibold)).shadow(color: .black.opacity(0.9), radius: 4, y: 1)
                    .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 18)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .onContinuousHover { phase in
                if case .active(let point) = phase {
                    offset = CGSize(width: (point.x / proxy.size.width - 0.5) * 22, height: point.y / proxy.size.height * 8 - 3)
                } else { offset = .zero }
            }
        }.frame(height: 156)
    }
}

struct AppearanceView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var look = MacLook.shared
    @State private var screens = NSScreen.screens
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            NotchPreview(look: look)
            section("모양") {
                HStack {
                    Text("화면 모드")
                    Spacer()
                    Picker("화면 모드", selection: $look.mode) {
                        ForEach(WindowTone.allCases, id: \.self) { mode in Text(mode.rawValue).tag(mode) }
                    }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 316, alignment: .trailing)
                }
                Divider()
                HStack(spacing: 9) {
                    Text("강조 색상")
                    Spacer()
                    ForEach(Array(MacLook.swatches.enumerated()), id: \.element) { index, hex in
                        let selected = hex == look.accent
                        Button { look.accent = hex } label: {
                            Circle().fill(Color(rgb: hex)).frame(width: 25, height: 25)
                                .overlay { if selected { Image(systemName: "checkmark").foregroundStyle(.black) } }
                                .overlay { if selected { Circle().stroke(Color(rgb: hex)).padding(-3) } }
                        }
                        .buttonStyle(.plain).accessibilityLabel(MacLook.names[index])
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                    ColorPicker("사용자 색상", selection: Binding(get: { look.tint }, set: { color in
                        guard let c = NSColor(color).usingColorSpace(.sRGB) else { return }
                        look.accent = (Int(c.redComponent * 255) << 16) | (Int(c.greenComponent * 255) << 8) | Int(c.blueComponent * 255)
                    }), supportsOpacity: false).labelsHidden()
                }
            }
            section("노치") {
                Toggle(isOn: $look.notch) { detail("노치 사용", "화면 상단 중앙을 클릭해 카드를 열거나 사진을 놓아 변환하세요. 노치를 끄면 Dock에 앱이 표시됩니다.") }
                Divider()
                Toggle(isOn: $look.eyes) { detail("눈으로 반응하기", "동작 줄이기를 켜면 눈이 움직이지 않습니다.") }.disabled(!look.notch)
                Divider()
                HStack {
                    detail("외장 디스플레이", "선택한 화면이 없으면 주 화면 상단에 표시합니다.")
                    Spacer()
                    Picker("표시 위치", selection: $look.screen) {
                        Text("주 화면 상단 중앙").tag("")
                        ForEach(screens, id: \.notchIdentifier) { screen in
                            Text(screen.localizedName).tag(screen.notchIdentifier)
                        }
                        if !look.screen.isEmpty && !screens.contains(where: { $0.notchIdentifier == look.screen }) {
                            Text("연결 대기 중").tag(look.screen)
                        }
                    }.labelsHidden().frame(maxWidth: 190, alignment: .trailing).disabled(!look.notch)
                }
            }.toggleStyle(.switch)
            section("노치 빠른 제어") {
                let features = look.quick.order.filter(model.isFeatureEnabled)
                HStack {
                    Text("왼쪽부터 표시할 순서를 정하세요. 여기서 숨겨도 기능은 계속 작동합니다.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("빠른 제어 열기") { model.openQuickControls.send() }
                        .disabled(!look.notch).fixedSize()
                }
                if features.isEmpty {
                    Button("일반 설정에서 기능 켜기") { model.openFeature(.appSettings) }
                }
                ForEach(features) { feature in
                    HStack(spacing: 12) {
                        Image(systemName: feature.symbol).frame(width: 20).foregroundStyle(.tint)
                        Text(feature.quickTitle)
                        Spacer()
                        ForEach([-1, 1], id: \.self) { step in
                            Button { look.quick.move(feature, by: step, among: features) } label: {
                                Image(systemName: step < 0 ? "chevron.up" : "chevron.down").frame(width: 16)
                            }
                            .disabled(feature == (step < 0 ? features.first : features.last))
                            .accessibilityLabel(feature.quickTitle + (step < 0 ? " 앞으로 이동" : " 뒤로 이동"))
                        }
                        Toggle("\(feature.quickTitle) 표시", isOn: Binding(
                            get: { !look.quick.hidden.contains(feature) },
                            set: { value in
                                if value { look.quick.hidden.remove(feature) }
                                else { look.quick.hidden.insert(feature) }
                            }
                        )).labelsHidden().toggleStyle(.switch)
                    }
                }
            }
            section("앱 아이콘") {
                ForEach(["D", "L"], id: \.self) { base in
                    HStack(spacing: 6) {
                        ForEach(0..<6) { index in
                            let id = base + String(index + 1)
                            let label = "\(id) \(MacLook.finishes[index])"
                            Button { look.icon = id } label: {
                                VStack(spacing: 4) {
                                    Image(nsImage: look.image(id)).resizable().aspectRatio(contentMode: .fit).frame(maxWidth: 62)
                                    Text(MacLook.finishes[index]).font(.caption)
                                }
                                .padding(5).frame(maxWidth: .infinity)
                                .background(look.icon == id ? look.tint.opacity(0.15) : Color.clear, in: RoundedRectangle(cornerRadius: 12))
                                .overlay { if look.icon == id { RoundedRectangle(cornerRadius: 12).stroke(look.tint, lineWidth: 1.5) } }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain).accessibilityLabel(label).help(label)
                            .accessibilityAddTraits(look.icon == id ? .isSelected : [])
                        }
                    }
                }
                Text("앱과 실행 중인 Dock에 적용합니다. Finder의 기본 아이콘은 D1 티타늄입니다.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }.onReceive(NotificationCenter.default.publisher(for: NSApplication.didChangeScreenParametersNotification)) { _ in
            screens = NSScreen.screens
        }
    }

    private func detail(_ title: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).fontWeight(.medium)
            Text(note).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.frame(maxWidth: .infinity, alignment: .leading)
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 11) {
            Text(title).font(.title3.weight(.semibold))
            VStack(alignment: .leading, spacing: 13, content: content)
                .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                .background(scheme == .dark ? Color(rgb: 0x191A1E) : .white, in: RoundedRectangle(cornerRadius: 15))
                .overlay { RoundedRectangle(cornerRadius: 15).strokeBorder(.primary.opacity(0.11)) }
        }
    }
}
