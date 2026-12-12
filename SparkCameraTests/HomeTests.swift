import XCTest
@testable import SparkCamera

final class HomeTests: XCTestCase {
    func testQuickActionsMatchDeclaredRoutes() throws {
        let items = try XCTUnwrap(Bundle.main.infoDictionary?["UIApplicationShortcutItems"] as? [[String: Any]])
        let actions = items.compactMap { $0["UIApplicationShortcutItemType"] as? String }.compactMap(SCShortcut.init)
        XCTAssertEqual(actions, [.shoot, .edit])
        XCTAssertNil(SCShortcut(rawValue: "other"))
    }

    func testResumeDraftStartsWithCommittedState() {
        var history = SCEditHistory()
        history.select(SCFilterTemplate.templates[1])
        history.setStrength(63)
        history.reframe(SCFraming(aspect: 0.8))
        var reopened = SCEditHistory(startingWith: history.current)
        XCTAssertFalse(reopened.canUndo)
        XCTAssertEqual(history.current, reopened.current)
        reopened.restore()
        reopened.undo()
        XCTAssertEqual(history.current, reopened.current)
    }

    @MainActor
    func testRootLaunchesIntoStudioWithoutCamera() throws {
        XCTAssertNotNil(UIImage(named: "Brand"))
        XCTAssertNotNil(UIImage(named: "Highland"))
        let home = SCHomeVC()
        home.loadViewIfNeeded()
        XCTAssertNil(home.presentedViewController)
        XCTAssertFalse(home.perform(.shoot))
        XCTAssertFalse(home.perform(.edit))
    }
}
