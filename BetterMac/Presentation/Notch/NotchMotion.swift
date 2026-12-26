import SwiftUI

enum NotchMotion {
    static let settle = Animation.spring(duration: 0.29, bounce: 0.22)
    static let reveal = Animation.timingCurve(0.22, 1, 0.36, 1, duration: 0.22)
    static let hover = Animation.easeOut(duration: 0.12)

    static func delay(for index: Int) -> TimeInterval {
        Double(min(5, max(0, index))) * 0.03
    }

    static func resistance(_ distance: CGFloat) -> CGFloat {
        9 * distance / (30 + abs(distance))
    }

    static func shouldClose(_ drag: CGSize) -> Bool {
        drag.height < -32 && abs(drag.width) < -drag.height
    }
}

// Keep the catch area stationary. Only the handle follows the drag, never a hardware control.
struct NotchGrip: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState(resetTransaction: Transaction(animation: NotchMotion.settle)) private var translation: CGFloat = 0
    @State private var hovered = false
    let close: () -> Void

    var body: some View {
        let pull = reduceMotion ? 0 : NotchMotion.resistance(translation)
        Capsule()
            .fill(.primary.opacity(hovered || translation != 0 ? 0.68 : 0.34))
            .frame(width: 38, height: 4)
            .scaleEffect(x: 1 + abs(pull) / 26, y: 1)
            .offset(y: pull)
            .frame(width: 100, height: 29)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
            .gesture(DragGesture(minimumDistance: 3, coordinateSpace: .global)
                .updating($translation) { value, offset, _ in offset = value.translation.height }
                .onEnded { drag in
                    if NotchMotion.shouldClose(drag.translation) { close() }
                })
            .onTapGesture(perform: close)
            .help("위로 밀거나 클릭해 노치 접기")
            .accessibilityHidden(true) // The header button and Escape provide the keyboard action.
    }
}

struct NotchChevron: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let open: Bool

    var body: some View {
        ChevronPath(direction: open ? -1 : 1)
            .stroke(style: StrokeStyle(lineWidth: 1.7, lineCap: .round, lineJoin: .round))
            .frame(width: 10, height: 5)
            .animation(reduceMotion ? nil : NotchMotion.settle, value: open)
    }
}

private struct ChevronPath: Shape {
    var direction: CGFloat
    var animatableData: CGFloat {
        get { direction }
        set { direction = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let lift = rect.height * direction / 2
        return Path { line in
            line.move(to: CGPoint(x: rect.minX, y: rect.midY - lift))
            line.addLine(to: CGPoint(x: rect.midX, y: rect.midY + lift))
            line.addLine(to: CGPoint(x: rect.maxX, y: rect.midY - lift))
        }
    }
}
