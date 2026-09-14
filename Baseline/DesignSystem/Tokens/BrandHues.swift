import Foundation

/// Layer 1 of the token system: **raw hex strings only**.
///
/// Nothing here has any meaning attached to it -- these are pigments, not
/// roles.  Views must never reference `BrandHues` directly; they consume
/// `Palette`, which maps these pigments onto semantic roles.  That indirection
/// is what makes a re-skin a one-file change.
///
/// Ramp naming follows the usual "higher number == darker" convention, so the
/// ink ramp reads `ink000` (white) through `ink1000` (near black).
///
/// The palette is deliberately **dark-first**: the ink ramp carries a faint
/// teal cast (green and blue both sit a few points above red) so that large
/// dark areas read as a cool ink wash rather than as dead grey, and so that a
/// teal-tinted card never looks like a colour mistake against its canvas.
enum BrandHues {

    // MARK: - Teal (primary / structural)

    /// Anchored on `teal700` = `#0F5257`, the brand's primary.  Teal carries
    /// structure, chrome and positive framing; it never signals "act now".
    static let teal900 = "#061F22"
    static let teal800 = "#0A383C"
    static let teal700 = "#0F5257"
    static let teal600 = "#166E74"
    static let teal400 = "#2F8E95"
    static let teal200 = "#B9DCDF"

    // MARK: - Amber (accent / attention)

    /// Anchored on `amber500` = `#E8A33D`.  Amber is rationed: primary
    /// actions, the focused state of a control, and caution.  If amber shows
    /// up twice on one screen, one of them is wrong.
    static let amber700 = "#5E3D0F"
    static let amber600 = "#C8871F"
    static let amber500 = "#E8A33D"
    static let amber400 = "#F3C077"
    static let amber300 = "#FBE2B4"

    // MARK: - Ink (neutrals, faintly teal-cast)

    static let ink000 = "#FFFFFF"
    static let ink050 = "#F2F6F6"
    static let ink100 = "#E3EBEB"
    static let ink200 = "#C8D5D6"
    static let ink400 = "#8A9C9F"
    static let ink600 = "#47585B"
    static let ink700 = "#253438"
    static let ink800 = "#162326"
    static let ink900 = "#0E1A1D"
    static let ink950 = "#0A1315"
    static let ink1000 = "#040A0B"

    // MARK: - Status hues

    /// Mint green, chosen to sit in the same cool family as the teal ramp so
    /// "money in" and "on brand" never fight each other.
    static let positiveDark = "#3FC08C"
    static let positiveLight = "#0E6B48"

    /// Coral red for dark surfaces, a deeper brick for light ones.  Kept well
    /// away from the amber hue so overspend never reads as a call to action.
    static let negativeDark = "#F0736A"
    static let negativeLight = "#B23028"

    /// Caution is deliberately a cousin of amber rather than a fourth hue:
    /// "attention" is one idea in this system, and splitting it across two
    /// nearly identical golds would only make the UI harder to read.
    static let cautionDark = "#EFAE3C"
    static let cautionLight = "#8A5510"

    // MARK: - Scrims

    /// Modal scrims carry their alpha in the hex string (`#RRGGBBAA`).
    static let scrimDark = "#020607CC"
    static let scrimLight = "#0A131599"
}
