import SwiftUI

/// The corner radius scale.
///
/// Radii are large on purpose -- 20pt on a card, 28pt on a sheet.  Combined
/// with the rounded type design it is the single strongest signal of the app's
/// identity, and it reads as deliberate softness rather than as a default.
///
/// Every rounded rectangle in the app should use `style: .continuous`: the
/// circular variant visibly kinks where the arc meets the straight edge at
/// these sizes, and at 20pt that kink is plainly visible on a card corner.
///
/// ## Nesting rule
///
/// A rounded shape inside another rounded shape takes the *next smaller* step,
/// never the same one.  A `control` (14pt) sitting inside a `card` (20pt) looks
/// concentric; two 20pt corners separated by 18pt of padding look like a
/// mistake.  In practice that gives three nesting levels -- `sheet` > `card` >
/// `control`/`badge` > `tight` -- which is as deep as any screen in this app
/// goes.
enum Radius {

    /// 20pt. Cards, panels, the hero balance container.
    static let card: CGFloat = 20
    /// 28pt. Sheets and full-width modal containers.
    static let sheet: CGFloat = 28
    /// 14pt. Buttons, keypad keys, segments, input fields.
    static let control: CGFloat = 14
    /// 12pt. Symbol badges and other small squares.
    static let badge: CGFloat = 12
    /// 8pt. The smallest rounding used; inline swatches and mini meters.
    static let tight: CGFloat = 8

    /// A radius large enough that any realistic control becomes a capsule.
    ///
    /// Prefer `Capsule()` wherever the shape is genuinely a pill -- it stays
    /// correct at any height, while a fixed radius has to be larger than half
    /// the height to look right.  This token exists only for the cases where a
    /// `RoundedRectangle` must *animate* between a boxy and a pill form, since
    /// the two are different shape types and cannot interpolate.
    static let pill: CGFloat = 999
}
