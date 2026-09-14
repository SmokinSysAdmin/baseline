import SwiftUI

/// A horizontal progress meter: budget used, goal funded, category share.
///
/// Takes a plain `Double` fraction, not a budget type, so the design system
/// stays independent of the domain layer.
///
/// ## The clamp is load-bearing
///
/// `fraction` is clamped to `0...1`, and non-finite input resolves to `0`.  A
/// `NaN` reaching a SwiftUI `frame(width:)` is a hard crash, not a visual
/// glitch -- and `NaN` is exactly what an upstream `spent / limit` produces when
/// a budget limit is zero, which is the default state of a newly created
/// budget.  Defending here means no caller can crash the app by dividing badly.
struct MeterBar: View {

    private let fraction: Double
    private let tint: Color
    private let height: CGFloat

    init(fraction: Double, tint: Color = Palette.brand, height: CGFloat = Spacing.meterThickness) {
        self.fraction = fraction
        self.tint = tint
        self.height = height
    }

    /// Clamps to `0...1` and turns `NaN` / infinity into `0`.
    static func clamped(_ value: Double) -> Double {
        guard value.isFinite else { return 0 }
        return min(max(value, 0), 1)
    }

    var body: some View {
        let progress = Self.clamped(fraction)

        return GeometryReader { proxy in
            // `max(NaN, 0)` is `NaN` in Swift, so the finiteness check has to
            // come first -- a `NaN` width would take the app down.
            let available = proxy.size.width.isFinite ? max(proxy.size.width, 0) : 0

            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Palette.surfaceSunken)

                Capsule()
                    .fill(tint)
                    .frame(width: available * progress)
            }
        }
        .frame(height: height)
        .animation(Motion.standard, value: progress)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Progress")
        .accessibilityValue("\(Int((progress * 100).rounded())) percent")
    }
}

#Preview {
    VStack(spacing: Spacing.l) {
        MeterBar(fraction: 0.18)
        MeterBar(fraction: 0.64, tint: Palette.caution)
        MeterBar(fraction: 1.4, tint: Palette.negative)
        MeterBar(fraction: Double.nan, tint: Palette.positive, height: 6)
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
