import SwiftUI

/// A circular meter with an optional figure in the middle.
///
/// ## Hand-rolled on purpose
///
/// This is a trimmed, stroked `Circle` rotated back a quarter turn -- not a
/// Swift Charts `SectorMark`.  Swift Charts is a large dependency whose API has
/// moved between releases, it draws a *chart* (with its own inset, scale and
/// accessibility behaviour) rather than a control, and a one-value donut is not
/// a chart.  Four stable SwiftUI primitives do the job with no import at all.
///
/// The ring starts at twelve o'clock because `Circle().trim` starts at three;
/// the `-90` degree rotation is the whole reason that modifier is here.
struct MeterRing: View {

    private let fraction: Double
    private let tint: Color
    private let lineWidth: CGFloat
    private let diameter: CGFloat
    private let centerTitle: String?
    private let centerCaption: String?

    init(
        fraction: Double,
        tint: Color = Palette.brand,
        lineWidth: CGFloat = Spacing.meterThickness,
        diameter: CGFloat = 112,
        centerTitle: String? = nil,
        centerCaption: String? = nil
    ) {
        self.fraction = fraction
        self.tint = tint
        self.lineWidth = lineWidth
        self.diameter = diameter
        self.centerTitle = centerTitle
        self.centerCaption = centerCaption
    }

    var body: some View {
        let progress = MeterBar.clamped(fraction)

        return ZStack {
            Circle()
                .stroke(
                    Palette.surfaceSunken,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )

            Circle()
                .trim(from: 0, to: progress)
                .stroke(
                    tint,
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))

            VStack(spacing: Spacing.hair) {
                if let centerTitle {
                    Text(centerTitle)
                        .font(Typography.titleM)
                        .monospacedDigit()
                        .foregroundStyle(Palette.textPrimary)
                        .lineLimit(1)
                }
                if let centerCaption {
                    Text(centerCaption)
                        .font(Typography.caption)
                        .foregroundStyle(Palette.textTertiary)
                        .lineLimit(1)
                }
            }
            .padding(lineWidth * 2)
        }
        .frame(width: diameter, height: diameter)
        .animation(Motion.standard, value: progress)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(centerCaption ?? "Progress")
        .accessibilityValue("\(Int((progress * 100).rounded())) percent")
    }
}

#Preview {
    HStack(spacing: Spacing.xl) {
        MeterRing(fraction: 0.42, centerTitle: "42%", centerCaption: "of budget")
        MeterRing(fraction: 1.0, tint: Palette.negative, diameter: 88, centerTitle: "Over")
    }
    .padding(Spacing.screenMargin)
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(Palette.canvas)
    .preferredColorScheme(.dark)
}
