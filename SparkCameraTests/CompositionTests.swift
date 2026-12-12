import XCTest
import UIKit
@testable import SparkCamera

final class CompositionTests: XCTestCase {
    private let frames = [
        CGRect(x: 17, y: 43, width: 300, height: 400),
        CGRect(x: 0, y: 0, width: 400, height: 300),
        CGRect(x: 11.5, y: 4.5, width: 320, height: 320),
        CGRect(x: 4, y: 8, width: 1920, height: 1080),
        CGRect(x: 10, y: 15, width: 270, height: 480),
        CGRect(x: 1, y: 1, width: 24, height: 18)
    ]

    func testGuideFamiliesAreCompleteAndDirectionsCycleExactlyOnce() {
        let choices = SCCompositionType.families.flatMap(\.orientations)
        XCTAssertEqual(choices.sorted { $0.rawValue < $1.rawValue }, SCCompositionType.allCases)
        for family in SCCompositionType.families {
            var current = family
            for option in family.orientations {
                XCTAssertEqual(current, option)
                XCTAssertEqual(current.family, family)
                XCTAssertFalse(current.advice.isEmpty)
                current = current.nextState()
            }
            XCTAssertEqual(current, family)
        }
    }

    func testPathsStayInsideEachFramingAndEmptyFramesDrawNothing() {
        for mode in SCCompositionType.allCases {
            XCTAssertTrue(mode.paths(in: .zero).isEmpty)
            XCTAssertTrue(mode.paths(in: .null).isEmpty)
            for frame in frames {
                let tolerance = frame.insetBy(dx: -0.001, dy: -0.001)
                let paths = mode.paths(in: frame)
                XCTAssertEqual(paths.isEmpty, mode == .off)
                for path in paths {
                    let bounds = path.cgPath.boundingBoxOfPath
                    XCTAssertFalse(bounds.isNull)
                    XCTAssertGreaterThanOrEqual(bounds.minX, tolerance.minX, mode.title)
                    XCTAssertGreaterThanOrEqual(bounds.minY, tolerance.minY, mode.title)
                    XCTAssertLessThanOrEqual(bounds.maxX, tolerance.maxX, mode.title)
                    XCTAssertLessThanOrEqual(bounds.maxY, tolerance.maxY, mode.title)
                }
                XCTAssertTrue(mode.anchors(in: frame).allSatisfy(tolerance.contains))
            }
        }
    }

    func testGoldenSpiralFollowsItsCornerAndShrinksByPhiPerQuarterTurn() throws {
        for frame in frames {
            for mode in SCCompositionType.spiralBR.orientations {
                let eye = try XCTUnwrap(mode.anchors(in: frame).first)
                XCTAssertEqual(eye.x > frame.midX, mode == .spiralTR || mode == .spiralBR)
                XCTAssertEqual(eye.y > frame.midY, mode == .spiralBL || mode == .spiralBR)
                let path = try XCTUnwrap(mode.paths(in: frame).first)
                var radii: [CGFloat] = []
                path.cgPath.applyWithBlock { element in
                    let curve = element.pointee
                    guard curve.type == .moveToPoint || curve.type == .addCurveToPoint else { return }
                    let p = curve.points[curve.type == .moveToPoint ? 0 : 2]
                    radii.append(hypot(p.x - eye.x, p.y - eye.y))
                }
                XCTAssertGreaterThan(radii.count, 8)
                // The first segment starts partway through a turn, exactly at the crop edge.
                // Every pair of subsequent knots four steps apart spans a quarter turn.
                for i in 5..<radii.count {
                    XCTAssertEqual(radii[i - 4] / radii[i], 1.61803398875, accuracy: 0.00001)
                }
            }
        }
    }

    func testGridIntersectionsAndTrianglePerpendicularsFollowTheActualCrop() throws {
        for frame in frames {
            let thirds = try XCTUnwrap(SCCompositionType.thirds.anchors(in: frame).first)
            let phi = try XCTUnwrap(SCCompositionType.phiGrid.anchors(in: frame).first)
            XCTAssertEqual((thirds.x - frame.minX) / frame.width, 1 / 3, accuracy: 0.00001)
            XCTAssertEqual((phi.y - frame.minY) / frame.height, 0.381966, accuracy: 0.00001)
            for mode in SCCompositionType.goldenTriangleLeft.orientations {
                let corner = CGPoint(x: mode == .goldenTriangleLeft ? frame.minX : frame.maxX, y: frame.minY)
                let first = try XCTUnwrap(mode.anchors(in: frame).first)
                let dy = mode == .goldenTriangleLeft ? -frame.height : frame.height
                let dot = frame.width * (first.x - corner.x) + dy * (first.y - corner.y)
                XCTAssertEqual(dot, 0, accuracy: 0.00001)
            }
        }
    }
}
