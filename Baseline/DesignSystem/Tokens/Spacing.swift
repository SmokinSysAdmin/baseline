import SwiftUI

/// The spacing scale.
///
/// A 4pt base grid, doubling at the top end.  Named steps rather than raw
/// numbers so that "tighten every card" stays a one-line change, and so that a
/// reviewer can tell an intentional 24 from a typo'd 23.
///
/// The app leans **generous**: a finance screen is mostly numbers, and numbers
/// need air around them or the screen reads as a spreadsheet.
enum Spacing {

    /// 2pt. Optical nudges only.
    static let hair: CGFloat = 2
    /// 4pt. Between a label and the value directly under it.
    static let xs: CGFloat = 4
    /// 8pt. Inside chips and badges.
    static let s: CGFloat = 8
    /// 12pt. Between rows in a list.
    static let m: CGFloat = 12
    /// 16pt. Default gap between sibling elements.
    static let l: CGFloat = 16
    /// 24pt. Between cards.
    static let xl: CGFloat = 24
    /// 32pt. Around a hero element.
    static let xxl: CGFloat = 32
    /// 40pt. Between major sections of a screen.
    static let section: CGFloat = 40

    // MARK: - Fixed layout values

    /// Padding inside a `SurfaceCard`.
    static let cardPadding: CGFloat = 18
    /// Left and right screen gutter.
    static let screenMargin: CGFloat = 20
    /// Minimum tappable row height.  44pt is the floor for a hit target.
    static let rowMinHeight: CGFloat = 44
    /// Height of a primary control: buttons, segments, keypad keys.
    static let controlHeight: CGFloat = 52
    /// Width of every separator and every stroked border in the system.
    static let hairlineWidth: CGFloat = 1
    /// Side of a standard symbol badge.
    static let badgeSide: CGFloat = 38
    /// Thickness of a meter, bar or ring.
    static let meterThickness: CGFloat = 10
}
