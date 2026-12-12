import XCTest
import UIKit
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

    @MainActor
    func testStudioArtworkLoadsFromAppBundleInOriginalColors() throws {
        for name in ["Highland", "Arcade", "Coast"] {
            let image = try XCTUnwrap(UIImage(named: name, in: .main, compatibleWith: nil), name)
            XCTAssertGreaterThan(image.size.width, 0, name)
            XCTAssertGreaterThan(image.size.height, 0, name)
        }
        for name in ["StudioCamera", "StudioPrints", "StudioAlbum", "StudioBook", "StudioDial", "StudioGrid"] {
            let icon = try XCTUnwrap(UIImage(named: name, in: .main, compatibleWith: nil), name)
            XCTAssertNotEqual(icon.renderingMode, .alwaysTemplate, name)
            XCTAssertGreaterThan(icon.size.width, 0, name)
            XCTAssertGreaterThan(icon.size.height, 0, name)
        }
    }

    @MainActor
    func testSubjectsStayOnTheGuideWithNoEmptyBorders() {
        for plate in SCStudioAlbum.collection {
            for size in [CGSize(width: 281, height: 454), CGSize(width: 522, height: 192),
                         CGSize(width: 684, height: 684), CGSize(width: 352, height: 675)] {
                let frame = plate.imageFrame(in: size)
                XCTAssertTrue(frame.insetBy(dx: -0.01, dy: -0.01).contains(CGRect(origin: .zero, size: size)))
                XCTAssertEqual(frame.minX + frame.width * plate.subjectPoint.x,
                               plate.guidePoint.x * size.width, accuracy: 0.01)
                XCTAssertEqual(frame.minY + frame.height * plate.subjectPoint.y,
                               plate.guidePoint.y * size.height, accuracy: 0.01)
            }
        }
    }

    @MainActor
    func testStudioActionsStayTappableAcrossResizes() throws {
        let home = SCHomeVC()
        home.loadViewIfNeeded()
        let root = try XCTUnwrap(home.view)
        let identifiers = ["拍摄", "导入照片", "本机草稿"]
        // Resize the same hierarchy to catch stale frames after rotating or resizing a window.
        for size in [CGSize(width: 320, height: 568), CGSize(width: 568, height: 320),
                     CGSize(width: 600, height: 264), CGSize(width: 390, height: 844),
                     CGSize(width: 844, height: 390), CGSize(width: 768, height: 1024),
                     CGSize(width: 1366, height: 1024), CGSize(width: 320, height: 568)] {
            root.frame = CGRect(origin: .zero, size: size)
            root.setNeedsLayout()
            root.layoutIfNeeded()

            let buttons = descendants(of: root)
            var occupied: [String: CGRect] = [:]
            for id in identifiers {
                let context = "\(id) at \(size)"
                let matches = buttons.filter { $0.accessibilityIdentifier == id }
                XCTAssertEqual(matches.count, 1, context)
                let button = try XCTUnwrap(matches.first, context)
                XCTAssertTrue(button.isEnabled && button.isUserInteractionEnabled, context)
                let frame = button.convert(button.bounds, to: root)
                XCTAssertGreaterThanOrEqual(frame.width, 44, context)
                XCTAssertGreaterThanOrEqual(frame.height, 44, context)
                XCTAssertTrue(root.safeAreaLayoutGuide.layoutFrame.contains(frame), context)
                for (other, rect) in occupied {
                    XCTAssertTrue(frame.intersection(rect).isEmpty, "\(context) overlaps \(other)")
                }
                occupied[id] = frame
                // Geometry alone misses a transparent overlay intercepting touches.
                let center = CGPoint(x: frame.midX, y: frame.midY)
                let hit = try XCTUnwrap(root.hitTest(center, with: nil), context)
                XCTAssertTrue(hit === button || hit.isDescendant(of: button), context)
            }
        }
    }

    @MainActor
    private func descendants(of root: UIView) -> [UIButton] {
        if let button = root as? UIButton { return [button] }
        return root.subviews.flatMap { descendants(of: $0) }
    }
}
