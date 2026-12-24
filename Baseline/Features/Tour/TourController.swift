import CoreGraphics
import Foundation
import Observation

/// A control the guided tour can point at. Views mark themselves with
/// `tourTarget(_:)`.
enum TourTarget: Hashable, Sendable {
    /// The tab bar along the bottom of the screen.
    case tabBar
    case newEntryButton
    /// The newest row in the ledger, once the user has made one.
    case newestEntry
    case inviteRow
}

/// One stop on the tour.
struct TourStep: Equatable, Sendable {

    enum Advance: Equatable, Sendable {
        /// The arrow button moves on.
        case next
        /// The user has to tap the highlighted control itself.
        case tapTarget
        /// The last step: keep or delete the entry made during the tour.
        case finish
    }

    let tab: AppTab
    let target: TourTarget?
    let text: String
    let advance: Advance

    static let all: [TourStep] = [
        TourStep(tab: .home, target: .tabBar,
                 text: "Move around Baseline with the tabs along the bottom: Home, Ledger, Envelopes, Insights and Settings.",
                 advance: .next),
        TourStep(tab: .home, target: nil,
                 text: "Home shows your balances, this month's spending and the bills coming up, at a glance.",
                 advance: .next),
        TourStep(tab: .ledger, target: .newEntryButton,
                 text: "Let's record your first entry. Tap New entry.",
                 advance: .tapTarget),
        TourStep(tab: .ledger, target: .newestEntry,
                 text: "There it is. Tap any entry to see or change it, or swipe it left to delete it.",
                 advance: .next),
        TourStep(tab: .budgets, target: nil,
                 text: "Envelopes hold the money set aside for each spending category. It carries over from month to month, and reconciled spending comes out of it.",
                 advance: .next),
        TourStep(tab: .insights, target: nil,
                 text: "Insights shows where your money goes, by category and over time.",
                 advance: .next),
        TourStep(tab: .settings, target: .inviteRow,
                 text: "Invite your family here. Settings is also where you turn on the Face ID lock and manage accounts and categories.",
                 advance: .next),
        TourStep(tab: .home, target: nil,
                 text: "You're all set. You can take this tour again from Settings.",
                 advance: .finish),
    ]
}

/// Runs the guided tour: which step is showing, and what the user made
/// along the way.
///
/// Completion is remembered per person, per phone, so each family member gets
/// their own tour. It is marked done only when the tour is finished or
/// skipped; quitting the app midway simply offers it again next time.
@Observable
@MainActor
final class TourController {

    enum Phase: Equatable {
        case inactive
        case showing
        /// The entry editor is open; the overlay steps aside until it closes.
        case editing
    }

    private(set) var phase: Phase = .inactive
    private(set) var stepIndex = 0

    /// The entry recorded during the tour, which the last step offers to
    /// delete for anyone who was only trying things out.
    private(set) var createdEntryID: UUID?

    /// Where each marked control currently is on screen, reported by
    /// ``SwiftUI/View/tourTarget(_:)``.
    var targetFrames: [TourTarget: CGRect] = [:]

    let steps: [TourStep]

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let doneKey: String
    @ObservationIgnored private var entriesBeforeEditing: Set<UUID> = []

    init(userID: UUID, steps: [TourStep] = TourStep.all, defaults: UserDefaults = .standard) {
        self.steps = steps
        self.defaults = defaults
        self.doneKey = Self.doneKey(for: userID)
    }

    nonisolated static func doneKey(for userID: UUID) -> String {
        "baseline.tour.done.\(userID.uuidString.lowercased())"
    }

    var isDone: Bool { defaults.bool(forKey: doneKey) }

    var current: TourStep? {
        phase == .showing && steps.indices.contains(stepIndex) ? steps[stepIndex] : nil
    }

    /// Where the current step sits, for the progress dots.
    var progress: (index: Int, count: Int) { (stepIndex, steps.count) }

    // MARK: - Driving the tour

    /// Starts from the beginning, whether or not it was done before.
    func start() {
        stepIndex = 0
        createdEntryID = nil
        phase = .showing
    }

    func startIfNeeded() {
        if !isDone && phase == .inactive { start() }
    }

    func next() {
        guard phase == .showing else { return }
        if stepIndex + 1 < steps.count {
            stepIndex += 1
        } else {
            end()
        }
    }

    /// Leaves the tour for good. Anything made during it stays.
    func skip() { end() }

    // MARK: - The first entry

    /// The New entry button was tapped. Remembers which entries already
    /// existed, so the one made next can be recognised.
    func editorOpened(existingEntries: Set<UUID>) {
        guard current?.advance == .tapTarget else { return }
        entriesBeforeEditing = existingEntries
        phase = .editing
    }

    /// The editor closed. If an entry was saved the tour moves on and points
    /// at it; if the editor was cancelled it asks again.
    func editorClosed(currentEntries: Set<UUID>) {
        guard phase == .editing else { return }
        phase = .showing
        if let made = currentEntries.subtracting(entriesBeforeEditing).first {
            createdEntryID = made
            next()
        }
    }

    /// The tour's own entry, once it is deleted or kept, is no longer offered.
    func forgetCreatedEntry() { createdEntryID = nil }

    private func end() {
        phase = .inactive
        stepIndex = 0
        defaults.set(true, forKey: doneKey)
    }
}
