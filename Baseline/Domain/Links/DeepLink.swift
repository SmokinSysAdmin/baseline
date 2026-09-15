import Foundation

/// Every in-app destination a `URL` can resolve to.
///
/// ## Ships now, registers later
/// This type and `DeepLinkParser` exist and are fully tested starting now,
/// even though no `Info.plist` / `CFBundleURLTypes` entry yet registers
/// `baseline://` with iOS -- that registration is deferred to Phase 2, once
/// there is a widget or a Shortcut that actually needs to hand the OS a URL
/// to open. Building the parser ahead of that registration means in-app
/// navigation (a notification tap, a Home screen button) can route through
/// `DeepLink` today, and when the Phase 2 URL-scheme registration lands,
/// widgets and Shortcuts need no new parsing logic -- they just need to hand
/// a `baseline://…` URL to the same parser that already works.
enum DeepLink: Equatable, Hashable, Sendable {

    /// Open the transaction entry form.
    case addTransaction

    /// Open the budget with this id.
    case budget(UUID)

    /// Open the account with this id.
    case account(UUID)

    /// Open the insights screen.
    case insights
}
