import XCTest
@testable import SparkCamera

final class InteractionTests: XCTestCase {
    func testEveryPresetCanFadeToOriginalWithoutLosingRecipe() {
        for template in SCFilterTemplate.templates.dropFirst() {
            var edits = SCEditHistory()
            edits.select(template)
            let preset = edits.current
            edits.beginDrag()
            for percentage in 0...100 { edits.setStrength(Float(100 - percentage)) }
            edits.endDrag()
            XCTAssertTrue(edits.current.isOriginal, template.name)
            XCTAssertTrue(edits.current.modified.isEmpty)
            edits.undo()
            XCTAssertEqual(edits.current, preset)
            edits.redo()
            XCTAssertEqual(edits.current.strength, 0)
            edits.setStrength(100)
            XCTAssertEqual(edits.current, preset)
        }
    }

    func testManualValueSurvivesStrengthAndResetUsesBlendedBaseline() {
        var edits = SCEditHistory()
        edits.select(SCFilterTemplate.templates[3])
        edits.change(.saturation, uiValue: -50)
        edits.setStrength(50)
        edits.setStrength(0)
        XCTAssertEqual(edits.current.values["饱和度"], 0.5)
        XCTAssertEqual(edits.current.modified, [.saturation])
        edits.setStrength(75)
        edits.change(.saturation, uiValue: nil)
        XCTAssertEqual(edits.current.values["饱和度"], 0.25)
        XCTAssertTrue(edits.current.modified.isEmpty)
        edits.setStrength(.nan)
        XCTAssertEqual(edits.current.strength, 75)
    }

    func testCustomPresetRenameIsConsistentAcrossHistory() {
        var edits = SCEditHistory()
        let preset = SCFilterTemplate.customTemplate(name: "街道", parameters: ["亮度": 0.1])
        edits.select(preset)
        edits.change(.grain, uiValue: 42)
        let expected = edits.current.values
        edits.undo()
        edits.rename("街道", to: "街头")
        edits.redo()
        XCTAssertEqual(edits.current.name, "街头")
        XCTAssertEqual(edits.current.values, expected)
        edits.undo()
        XCTAssertEqual(edits.current.name, "街头")
    }

    func testFrameIsIndependentOfColorAndUndoableWithFullReset() {
        var edits = SCEditHistory()
        let initial = edits.current.output
        let frame = SCFraming(aspect: 0.8, anchor: CGPoint(x: 0.32, y: 0.5))
        edits.reframe(frame)
        let crop = edits.current.output
        XCTAssertNotEqual(initial, crop)
        edits.select(SCFilterTemplate.templates[1])
        XCTAssertEqual(edits.current.framing, frame)
        let graded = edits.current
        edits.select(SCFilterTemplate.templates[0])
        XCTAssertEqual(edits.current.output, crop)
        XCTAssertFalse(edits.current.isOriginal)
        edits.undo()
        XCTAssertEqual(edits.current, graded)
        edits.restore()
        XCTAssertEqual(edits.current.output, initial)
        edits.undo()
        XCTAssertEqual(edits.current, graded)
        edits.redo()
        XCTAssertTrue(edits.current.isOriginal)
    }

    func testFrameKeepsIntegralPixelsAndBounds() {
        for size in [CGSize(width: 4033, height: 3024), CGSize(width: 117, height: 256), CGSize(width: 1, height: 3)] {
            for aspect: CGFloat in [0.8, 1, 1.5, 9 / 16, 16 / 9, .nan, 0, .infinity] {
                for position: CGFloat in [-1, 0, 0.15, 0.5, 1, 2, .nan] {
                    let rect = SCFraming(aspect: aspect, anchor: CGPoint(x: position, y: position)).rect(in: size)
                    XCTAssertTrue(CGRect(origin: .zero, size: size).contains(rect))
                    XCTAssertFalse(rect.isEmpty)
                    XCTAssertEqual(rect.integral, rect)
                    XCTAssertTrue(rect.width == size.width || rect.height == size.height)
                }
            }
        }
    }

    func testLevelHysteresisAndOverheadMode() {
        func reading(_ angle: Double, _ last: SCLevelReading? = nil) -> SCLevelReading {
            SCLevelReading(x: sin(angle * .pi / 180), y: -cos(angle * .pi / 180), previous: last)
        }
        for rightAngle: Double in [0, 90, 180, 270] {
            let aligned = reading(rightAngle)
            XCTAssertTrue(aligned.aligned)
            XCTAssertFalse(aligned.overhead)
            XCTAssertTrue(reading(rightAngle + 1, aligned).aligned)
            XCTAssertFalse(reading(rightAngle + 1.5, aligned).aligned)
            XCTAssertFalse(reading(rightAngle - 1).aligned)
        }
        let flat = SCLevelReading(x: 0, y: 0, previous: nil)
        XCTAssertTrue(flat.overhead && flat.aligned)
        let tilted = SCLevelReading(x: 0.21, y: 0.16, previous: flat)
        XCTAssertTrue(tilted.overhead)
        XCTAssertFalse(tilted.aligned)
        XCTAssertEqual(hypot(tilted.offset.x, tilted.offset.y), 32, accuracy: 0.01)
        XCTAssertFalse(SCLevelReading(x: 0.4, y: 0, previous: tilted).overhead)
    }
}
