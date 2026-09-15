import Foundation

/// Parses a `baseline://` URL into a `DeepLink`, or returns `nil` for
/// anything it does not recognize.
///
/// ## Recognized forms
/// - `baseline://add` -> `.addTransaction`
/// - `baseline://budget/<uuid>` -> `.budget(<uuid>)`
/// - `baseline://account/<uuid>` -> `.account(<uuid>)`
/// - `baseline://insights` -> `.insights`
///
/// ## Never crashes
/// Every branch either produces a `DeepLink` or falls through to `nil`;
/// there is no forced unwrap and no assumption that a malformed URL cannot
/// occur. A deep link can arrive from outside the app's control (a
/// hand-typed URL, a stale link from a previous app version, a malicious
/// link shared as a message), so this type treats every input as untrusted.
///
/// ## Scheme comparison is case-insensitive
/// URL schemes are case-insensitive per RFC 3986 §3.1 -- `BASELINE://add`
/// and `baseline://add` name the same scheme. Comparing case-sensitively
/// would silently reject a technically-valid link for a reason a user could
/// never guess, so the scheme (and the host, which drives the `switch`
/// below) are both compared without regard to case.
///
/// ## Exact matches only -- no trailing path segments
/// `baseline://budget/<uuid>/extra` is rejected, not accepted with `extra`
/// ignored -- and so is `baseline://add/extra`, even though `add` takes no
/// identifier at all. A deep link here names one destination, not a route
/// with sub-paths; an unexpected trailing segment is far more likely to be a
/// mis-copied link (a trailing slug pasted in by accident) than intentional
/// extra context this parser should silently discard. This rule is applied
/// uniformly across every host so the parser has one policy, not a
/// special case per destination.
struct DeepLinkParser {

    /// The URL scheme every recognized deep link uses.
    static let scheme = "baseline"

    init() {}

    /// Parses `url`, returning `nil` for any scheme, host, or path this
    /// parser does not recognize.
    func parse(_ url: URL) -> DeepLink? {
        guard let scheme = url.scheme, scheme.caseInsensitiveCompare(Self.scheme) == .orderedSame else {
            return nil
        }
        guard let host = url.host?.lowercased() else {
            return nil
        }

        // Computed once: every host below is checked against the same path
        // segments, whether it expects zero of them or exactly one.
        let segments = url.pathComponents.filter { $0 != "/" }

        switch host {
        case "add":
            return segments.isEmpty ? .addTransaction : nil
        case "insights":
            return segments.isEmpty ? .insights : nil
        case "budget":
            return singleUUID(in: segments).map(DeepLink.budget)
        case "account":
            return singleUUID(in: segments).map(DeepLink.account)
        default:
            return nil
        }
    }

    // MARK: - Private

    /// The one `UUID` this link's path must consist of, or `nil` if
    /// `segments` is empty, malformed, or has more than one entry.
    private func singleUUID(in segments: [String]) -> UUID? {
        guard segments.count == 1, let id = UUID(uuidString: segments[0]) else {
            return nil
        }
        return id
    }
}
