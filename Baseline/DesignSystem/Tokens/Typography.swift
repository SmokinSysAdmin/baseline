import SwiftUI

/// Type roles for the app.
///
/// ## Two deliberate constraints
///
/// **System fonts only.**  A custom face would need a `UIAppFonts` entry in the
/// Info.plist plus a font file in the bundle, which adds a runtime failure mode
/// (missing font -> silent substitution) to a project that cannot be compiled
/// locally.  `.rounded` carries the personality instead: it is warmer than the
/// default face, reads well at large sizes, and pairs with 20pt corners.
///
/// **Text-style based, never point-size based.**  Every role is built with
/// `Font.system(_:design:weight:)` so it scales with Dynamic Type for free.
/// The one role that must be contained -- the hero balance -- is capped with
/// ``View/cappedForDisplayAmount()`` rather than by pinning its size.
enum Typography {

    /// The hero balance.  `.largeTitle` is ~34pt at the default size.
    static let displayAmount = Font.system(.largeTitle, design: .rounded, weight: .semibold)

    /// Screen-level and card-level headings.
    static let titleL = Font.system(.title2, design: .rounded, weight: .semibold)

    /// Row titles and section headings.
    static let titleM = Font.system(.headline, design: .rounded, weight: .semibold)

    /// Control labels, chips, buttons.
    static let label = Font.system(.subheadline, design: .rounded, weight: .medium)

    /// Running text.  Default design, because paragraphs in a rounded face get
    /// tiring to read.
    static let body = Font.system(.body, design: .default, weight: .regular)

    /// Metadata, timestamps, helper text.
    static let caption = Font.system(.caption, design: .rounded, weight: .medium)

    /// Any figure that appears in a column.  Monospaced digits mean a ledger
    /// does not jitter as values change, which is the whole reason money gets
    /// its own role.
    static let numeric = Font.system(.body, design: .rounded, weight: .medium).monospacedDigit()

    /// Monospaced-digit caption, for secondary figures under a total.
    static let numericCaption = Font.system(.caption, design: .rounded, weight: .medium).monospacedDigit()
}

extension View {

    /// Caps Dynamic Type growth at `.accessibility2` for the hero balance.
    ///
    /// Without a cap, an accessibility-5 user turns a 34pt balance into
    /// something several times the width of its card, and the card either
    /// clips the number or reflows the whole screen around it.  Capping the
    /// *one* oversized role -- while leaving every other role uncapped -- keeps
    /// the app accessible without letting one string break the layout.
    func cappedForDisplayAmount() -> some View {
        dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }
}
