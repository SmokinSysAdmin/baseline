import UIKit
import XCTest
@testable import Baseline

/// Tests for ``PrivacyShield`` against the host app's real window scene.
///
/// Each test uses its own `NotificationCenter`, so the notifications posted here
/// never reach the shield the running app installed, and the real scene's
/// lifecycle never reaches the shield under test.
@MainActor
final class PrivacyShieldTests: XCTestCase {

    private var center: NotificationCenter!
    private var shield: PrivacyShield!

    override func setUp() async throws {
        center = NotificationCenter()
        shield = PrivacyShield(notificationCenter: center)
    }

    override func tearDown() async throws {
        if let scene = try? hostScene() {
            center.post(name: UIScene.didActivateNotification, object: scene)
        }
        shield = nil
        center = nil
    }

    private func hostScene() throws -> UIWindowScene {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        return try XCTUnwrap(scene, "the tests need the host app's window scene")
    }

    private func coverWindows(in scene: UIWindowScene) -> [UIWindow] {
        scene.windows.filter { $0.windowLevel == PrivacyShield.windowLevel && !$0.isHidden }
    }

    func testNothingIsShownUntilTheSceneDeactivates() throws {
        let scene = try hostScene()

        XCTAssertFalse(shield.isShielding(scene))
        XCTAssertTrue(coverWindows(in: scene).isEmpty)
    }

    func testDeactivatingShowsACoverWindowAboveAlerts() throws {
        let scene = try hostScene()

        center.post(name: UIScene.willDeactivateNotification, object: scene)

        XCTAssertTrue(shield.isShielding(scene))
        XCTAssertEqual(coverWindows(in: scene).count, 1)
        XCTAssertGreaterThan(PrivacyShield.windowLevel, UIWindow.Level.alert)
    }

    /// The window sits over every presentation in the app's window, so it must
    /// never be left up once the user is back.
    func testReactivatingHidesTheCover() throws {
        let scene = try hostScene()

        center.post(name: UIScene.willDeactivateNotification, object: scene)
        center.post(name: UIScene.didActivateNotification, object: scene)

        XCTAssertFalse(shield.isShielding(scene))
        XCTAssertTrue(coverWindows(in: scene).isEmpty)
    }

    func testRepeatedDeactivationReusesOneWindow() throws {
        let scene = try hostScene()

        for _ in 0..<3 {
            center.post(name: UIScene.willDeactivateNotification, object: scene)
            center.post(name: UIScene.didActivateNotification, object: scene)
        }
        center.post(name: UIScene.willDeactivateNotification, object: scene)

        XCTAssertEqual(coverWindows(in: scene).count, 1)
    }

    func testANotificationWithoutAWindowSceneIsIgnored() throws {
        let scene = try hostScene()

        center.post(name: UIScene.willDeactivateNotification, object: nil)

        XCTAssertFalse(shield.isShielding(scene))
        XCTAssertTrue(coverWindows(in: scene).isEmpty)
    }
}
