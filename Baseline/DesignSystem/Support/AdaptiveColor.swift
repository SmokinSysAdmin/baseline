import SwiftUI
import UIKit

/// Layer 3 of the token system: turns a *pair* of hex strings into one
/// scheme-aware `Color`.
///
/// The app is designed dark-first, but iOS will hand us a light trait
/// collection whenever the user asks for one, and a hard-coded dark palette in
/// light mode looks broken rather than intentional.  Every semantic token
/// therefore carries both values.
///
/// Implemented with `UIColor(dynamicProvider:)` rather than an asset catalog on
/// purpose.  A hand-authored `.colorset/Contents.json` is unverifiable JSON
/// whose failure mode is a *silent* fallback to black at runtime; a Swift
/// constant is compiler-checked, greppable, and diffable.  `UIColor`'s dynamic
/// provider has also been stable since iOS 13, which matters because this
/// project is authored without a Swift toolchain to compile against.
///
/// `import UIKit` is fine in the design system -- the Foundation-only rule
/// applies to `Baseline/Domain/`, which this is not.
enum AdaptiveColor {

    /// Builds a colour that resolves `dark` in dark mode and `light`
    /// everywhere else.  Unparseable hex resolves to `HexColor.fallback`.
    static func make(dark: String, light: String) -> Color {
        let darkColor = uiColor(dark)
        let lightColor = uiColor(light)
        let dynamic = UIColor(dynamicProvider: { traits in
            traits.userInterfaceStyle == .dark ? darkColor : lightColor
        })
        return Color(uiColor: dynamic)
    }

    /// Builds a colour that does not vary by scheme.  Used for the handful of
    /// roles that are anchored to a fill rather than to a background -- the
    /// label on an amber button has to stay dark ink in both schemes, because
    /// the amber underneath it does not get lighter in light mode.
    static func fixed(_ hex: String) -> Color {
        Color.fromHex(hex)
    }

    private static func uiColor(_ hex: String) -> UIColor {
        let rgba = HexColor.componentsOrFallback(hex)
        return UIColor(
            red: CGFloat(rgba.red) / 255.0,
            green: CGFloat(rgba.green) / 255.0,
            blue: CGFloat(rgba.blue) / 255.0,
            alpha: CGFloat(rgba.alpha) / 255.0
        )
    }
}
