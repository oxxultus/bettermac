import SwiftUI

struct BatteryPolicyEditor: View {
    let current: Double
    @Binding var target: Double
    let targetRange: ClosedRange<Double>
    let domain: ClosedRange<Double>
    let step: Double
    let unit: String
    let accent: Color
    let targetLabel: String
    var referenceValue: Double? = nil
    var referenceLabel: String? = nil
    let lowerBoundaryLabel: String
    let upperBoundaryLabel: String
    let highlightedRange: (Double) -> ClosedRange<Double>
    var compact = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var revealProgress = 0.0

    private func position(_ value: Double) -> Double {
        min(max((value - domain.lowerBound) / (domain.upperBound - domain.lowerBound), 0), 1)
    }

    private func updateTarget(location: CGFloat, width: CGFloat) {
        guard width > 0 else { return }
        let ratio = min(max(Double(location / width), 0), 1)
        let raw = domain.lowerBound + ratio * (domain.upperBound - domain.lowerBound)
        let stepped = (raw / step).rounded() * step
        target = min(max(stepped, targetRange.lowerBound), targetRange.upperBound)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("현재 \(current, specifier: "%.1f")\(unit)", systemImage: "circle.fill")
                    .foregroundStyle(current > target ? .orange : accent)
                Spacer()
                Text("\(targetLabel) \(target, specifier: "%.0f")\(unit)")
                    .foregroundStyle(.secondary)
                if !compact, let referenceValue, let referenceLabel {
                    Text("· \(referenceLabel) \(referenceValue, specifier: "%.0f")\(unit)")
                        .foregroundStyle(.tertiary)
                }
            }
            .font(.caption.weight(.medium))
            .monospacedDigit()
            GeometryReader { geometry in
                let width = geometry.size.width
                let range = highlightedRange(target)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.secondary.opacity(0.15)).frame(height: 8)
                    Capsule()
                        .fill(accent.opacity(0.55))
                        .frame(width: width * abs(position(range.upperBound) - position(range.lowerBound)) * revealProgress, height: 8)
                        .offset(x: width * min(position(range.lowerBound), position(range.upperBound)))
                    Path { path in
                        for boundary in [targetRange.lowerBound, targetRange.upperBound] {
                            let x = min(max(width * position(boundary), 0.5), width - 0.5)
                            path.move(to: CGPoint(x: x, y: 1))
                            path.addLine(to: CGPoint(x: x, y: 27))
                        }
                    }
                    .stroke(Color.secondary.opacity(0.75), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                    Rectangle()
                        .fill(Color.primary.opacity(0.8))
                        .frame(width: 2, height: 18)
                        .offset(x: width * position(target) - 1)
                    Circle()
                        .fill(Color(nsColor: .windowBackgroundColor))
                        .frame(width: 16, height: 16)
                        .overlay(Circle().stroke(accent, lineWidth: 3))
                        .offset(x: width * position(target) - 8)
                    if let referenceValue {
                        Rectangle()
                            .fill(accent.opacity(0.65))
                            .frame(width: 2, height: 14)
                            .offset(x: width * position(referenceValue) - 1)
                        Circle()
                            .fill(accent.opacity(0.85))
                            .frame(width: 9, height: 9)
                            .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                            .offset(x: width * position(referenceValue) - 4.5)
                            .allowsHitTesting(false)
                    }
                    Circle()
                        .fill(current > target ? Color.orange : accent)
                        .frame(width: 11, height: 11)
                        .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 2))
                        .offset(x: width * position(current) - 5.5)
                }
                .frame(height: 28)
                .contentShape(Rectangle())
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { updateTarget(location: $0.location.x, width: width) }
                )
            }
            .frame(height: 28)
            if !compact {
            GeometryReader { geometry in
                let labelWidth: CGFloat = 100
                let width = geometry.size.width
                Text("\(lowerBoundaryLabel) \(targetRange.lowerBound, specifier: "%.0f")\(unit)")
                    .frame(width: labelWidth, alignment: .trailing)
                    .offset(x: min(max(width * position(targetRange.lowerBound) - labelWidth, 0), width - labelWidth))
                Text("\(upperBoundaryLabel) \(targetRange.upperBound, specifier: "%.0f")\(unit)")
                    .frame(width: labelWidth, alignment: .leading)
                    .offset(x: min(max(width * position(targetRange.upperBound), 0), width - labelWidth))
            }
            .frame(height: 14)
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .monospacedDigit()
            }
        }
        .padding(.vertical, 4)
        .onAppear {
            if reduceMotion { revealProgress = 1 }
            else { withAnimation(.easeOut(duration: 0.6)) { revealProgress = 1 } }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("현재 \(current, specifier: "%.0f")\(unit), \(targetLabel) \(target, specifier: "%.0f")\(unit)")
        .accessibilityHint("좌우로 조절하여 기준을 변경합니다.")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: target = min(target + step, targetRange.upperBound)
            case .decrement: target = max(target - step, targetRange.lowerBound)
            @unknown default: break
            }
        }
    }
}
