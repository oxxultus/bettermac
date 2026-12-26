import SwiftUI

struct NotchReveal: View, Animatable {
    var visibleHeight: CGFloat
    let radius: CGFloat

    var visibleWidth: CGFloat = 0

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(visibleHeight, visibleWidth) }
        set { visibleHeight = newValue.first; visibleWidth = newValue.second }
    }

    var body: some View {
        // The panel resizes immediately. Interpolate height once and never animate the mask's center.
        UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)
            .frame(width: visibleWidth > 0 ? visibleWidth : nil, height: visibleHeight)
            .transaction { $0.animation = nil }
    }
}
