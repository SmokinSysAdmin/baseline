import SwiftUI

/// Layer 2 of the token system: **semantic roles**.  This is the only colour
/// layer a view is allowed to touch.
///
/// The rule is strict for a reason.  Once a view says `BrandHues.teal600`, the
/// next palette revision becomes a codebase-wide search-and-replace with no
/// way to tell a structural teal from a decorative one.  Once every view says
/// `Palette.brand`, a revision is a single file.
///
/// ## The identity, in words
///
/// * A **deep ink canvas** with a faint teal cast, not black and not grey.
/// * Content sits on **raised, teal-leaning surfaces** with generous 20pt
///   corners, separated by *hairlines* rather than by shadows or by boxes.
/// * **Teal** is structure: chrome, selection, categories, money in.
/// * **Amber** is rationed to primary actions and attention.  It appears as a
///   filled button or a thin hairline accent, never as a large field.
/// * Depth runs `sunken -> canvas -> surface -> surfaceRaised`, a four-step
///   scale, so a card on a card still reads correctly.
enum Palette {

    // MARK: - Ground

    /// The app's ground plane.  Everything else sits on this.
    static let canvas = AdaptiveColor.make(dark: BrandHues.ink950, light: BrandHues.ink050)

    /// Default content plane: lists, sheets, bars.
    static let surface = AdaptiveColor.make(dark: BrandHues.ink900, light: BrandHues.ink000)

    /// One step above `surface`: cards, the hero balance, anything that should
    /// feel picked up off the page.
    static let surfaceRaised = AdaptiveColor.make(dark: BrandHues.ink800, light: BrandHues.ink000)

    /// One step below `canvas`: wells, meter tracks, keypad recesses, and the
    /// shielded-amount capsule.
    static let surfaceSunken = AdaptiveColor.make(dark: BrandHues.ink1000, light: BrandHues.ink100)

    /// The 1pt separator that does the work shadows would otherwise do.
    static let hairline = AdaptiveColor.make(dark: BrandHues.ink700, light: BrandHues.ink200)

    // MARK: - Text

    static let textPrimary = AdaptiveColor.make(dark: BrandHues.ink050, light: BrandHues.ink900)
    static let textSecondary = AdaptiveColor.make(dark: BrandHues.ink200, light: BrandHues.ink600)
    static let textTertiary = AdaptiveColor.make(dark: BrandHues.ink400, light: BrandHues.ink400)

    // MARK: - Brand (teal): structure and positive framing

    /// Foreground teal -- lifted to `teal400` in dark mode because the `teal700`
    /// anchor is a background colour there, not a legible foreground one.
    static let brand = AdaptiveColor.make(dark: BrandHues.teal400, light: BrandHues.teal700)

    /// Tinted fill that `brand` is legible on top of: selected segments,
    /// category chips, symbol badges.
    static let brandMuted = AdaptiveColor.make(dark: BrandHues.teal800, light: BrandHues.teal200)

    // MARK: - Accent (amber): primary action and attention

    static let accent = AdaptiveColor.make(dark: BrandHues.amber500, light: BrandHues.amber600)

    /// Tinted fill that `accent` is legible on top of.  Used for attention
    /// banners, never for a button.
    static let accentMuted = AdaptiveColor.make(dark: BrandHues.amber700, light: BrandHues.amber300)

    /// The label colour for content sitting *on* an amber fill.  Fixed dark
    /// ink in both schemes: amber does not get darker in light mode, so a
    /// scheme-aware label here would flip to white on gold and fail contrast.
    static let onAccent = AdaptiveColor.fixed(BrandHues.ink1000)

    // MARK: - Status

    static let positive = AdaptiveColor.make(dark: BrandHues.positiveDark, light: BrandHues.positiveLight)
    static let negative = AdaptiveColor.make(dark: BrandHues.negativeDark, light: BrandHues.negativeLight)
    static let caution = AdaptiveColor.make(dark: BrandHues.cautionDark, light: BrandHues.cautionLight)

    // MARK: - Overlay

    /// Behind sheets and confirmation dialogs.  Carries its own alpha.
    static let overlayScrim = AdaptiveColor.make(dark: BrandHues.scrimDark, light: BrandHues.scrimLight)
}
