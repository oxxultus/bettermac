import SwiftUI

struct NotchReveal: View, Animatable {
    var visibleHeight: CGFloat
    let radius: CGFloat

    var animatableData: CGFloat {
        get { visibleHeight }
        set { visibleHeight = newValue }
    }

    var body: some View {
        // The panel resizes immediately. Interpolate height once and never animate the mask's center.
        UnevenRoundedRectangle(bottomLeadingRadius: radius, bottomTrailingRadius: radius)
            .frame(height: visibleHeight)
            .transaction { $0.animation = nil }
    }
}
