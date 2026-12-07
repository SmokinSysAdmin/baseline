import XCTest
@testable import Baseline

/// The guided tour's step logic. The overlay itself is SwiftUI drawing; what
/// matters here is order, skipping, resuming and the first entry.
@MainActor
final class TourControllerTests: XCTestCase {

    private var defaults: UserDefaults!
    private let suite = "TourControllerTests"
    private let user = UUID()

    override func setUp() {
        defaults = UserDefaults(suiteName: suite)
        defaults.removePersistentDomain(forName: suite)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suite)
    }

    private func makeTour() -> TourController {
        TourController(userID: user, defaults: defaults)
    }

    private var entryStep: Int {
        TourStep.all.firstIndex { $0.advance == .tapTarget }!
    }

    func testANewUserIsShownTheTourFromTheFirstStep() {
        let tour = makeTour()
        tour.startIfNeeded()
        XCTAssertEqual(tour.phase, .showing)
        XCTAssertEqual(tour.current, TourStep.all.first)
    }

    func testTheArrowWalksThroughEveryStepAndThenEnds() {
        let tour = makeTour()
        tour.start()
        for _ in 1..<TourStep.all.count { tour.next() }
        XCTAssertEqual(tour.current?.advance, .finish)
        tour.next()
        XCTAssertEqual(tour.phase, .inactive)
        XCTAssertTrue(tour.isDone)
    }

    func testSkippingEndsTheTourForGoodButItCanBeReplayed() {
        let tour = makeTour()
        tour.start()
        tour.skip()
        XCTAssertTrue(tour.isDone)

        let later = makeTour()
        later.startIfNeeded()
        XCTAssertEqual(later.phase, .inactive, "a skipped tour is not offered again")

        later.start()
        XCTAssertEqual(later.phase, .showing, "but Settings can replay it")
    }

    /// Quitting midway is not the same as finishing.
    func testATourLeftHalfwayIsOfferedAgain() {
        let tour = makeTour()
        tour.start()
        tour.next()
        let afterRelaunch = makeTour()
        afterRelaunch.startIfNeeded()
        XCTAssertEqual(afterRelaunch.phase, .showing)
    }

    func testCompletionIsPerPerson() {
        makeTour().skip()
        let someoneElse = TourController(userID: UUID(), defaults: defaults)
        someoneElse.startIfNeeded()
        XCTAssertEqual(someoneElse.phase, .showing)
    }

    func testSavingAnEntryMovesOnAndRemembersIt() {
        let tour = makeTour()
        tour.start()
        while tour.current?.advance != .tapTarget { tour.next() }
        let existing: Set<UUID> = [UUID()]
        let made = UUID()

        tour.editorOpened(existingEntries: existing)
        XCTAssertEqual(tour.phase, .editing)
        XCTAssertNil(tour.current, "the overlay steps aside while the editor is open")

        tour.editorClosed(currentEntries: existing.union([made]))
        XCTAssertEqual(tour.createdEntryID, made)
        XCTAssertEqual(tour.stepIndex, entryStep + 1)
        XCTAssertEqual(tour.current?.target, .newestEntry)
    }

    func testCancellingTheEditorAsksAgain() {
        let tour = makeTour()
        tour.start()
        while tour.current?.advance != .tapTarget { tour.next() }
        let existing: Set<UUID> = [UUID()]

        tour.editorOpened(existingEntries: existing)
        tour.editorClosed(currentEntries: existing)

        XCTAssertNil(tour.createdEntryID)
        XCTAssertEqual(tour.stepIndex, entryStep)
        XCTAssertEqual(tour.phase, .showing)
    }

    /// Opening the editor outside the entry step is ordinary use, not the tour.
    func testTheEditorOnlyCountsOnTheEntryStep() {
        let tour = makeTour()
        tour.start()
        tour.editorOpened(existingEntries: [])
        XCTAssertEqual(tour.phase, .showing)
        XCTAssertEqual(tour.stepIndex, 0)
    }

    func testEveryStepHasTextAndOnlyTheLastFinishes() {
        XCTAssertTrue(TourStep.all.allSatisfy { !$0.text.isEmpty })
        XCTAssertEqual(TourStep.all.filter { $0.advance == .finish }.count, 1)
        XCTAssertEqual(TourStep.all.last?.advance, .finish)
    }
}
