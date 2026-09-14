import SwiftUI

/// The entire motion vocabulary: two curves.
///
/// `standard` for anything that changes state in place -- a colour, an opacity,
/// a bar filling.  `emphasized` for anything that changes *position* or arrives
/// on screen, where a little overshoot makes the movement legible.
///
/// ## Why only two, and why nothing clever
///
/// Deliberately no `matchedGeometryEffect` and no custom `Transition` types.
/// Both are the highest-risk-per-unit-of-value APIs in SwiftUI: they fail in
/// ways that only show up at runtime (mismatched namespaces, views that
/// disappear mid-animation, geometry that is briefly `NaN`), and this project
/// has no simulator to catch that in.  Two well-chosen curves applied
/// consistently read as a considered app; a bespoke transition per screen reads
/// as a demo.
///
/// ## Which curve, where
///
/// | Change                                   | Curve         |
/// |------------------------------------------|---------------|
/// | Button press, tag selection, tint change | `standard`    |
/// | Meter bar or ring filling                | `standard`    |
/// | Privacy mask appearing over an amount    | `standard`    |
/// | Scope segment highlight moving           | `standard`    |
/// | A sheet or card arriving on screen       | `emphasized`  |
/// | A row being inserted into a ledger       | `emphasized`  |
///
/// Always prefer the value-scoped form -- `.animation(Motion.standard, value:)`
/// -- over the unscoped `.animation(_:)`, which animates *every* dependency of
/// the view it is attached to and is the usual cause of a control that
/// mysteriously eases in on first appearance.
enum Motion {

    /// 0.22s ease-out.  Short enough to feel like a response rather than an
    /// animation.
    static let standard: Animation = .easeOut(duration: 0.22)

    /// A spring with a touch of overshoot, damped hard enough not to wobble.
    static let emphasized: Animation = .spring(response: 0.38, dampingFraction: 0.86)

    /// How far a pressed control shrinks.  Pressing should be felt, not
    /// watched.
    static let pressedScale: CGFloat = 0.97

    /// Opacity of a disabled control.
    static let disabledOpacity: Double = 0.4
}
