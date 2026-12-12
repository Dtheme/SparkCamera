import XCTest
import CoreImage
@testable import SparkCamera

final class ColorTests: XCTestCase {
    private typealias RGB = (red: Int, green: Int, blue: Int)

    /// Average the center of each sRGB chip, outside the influence of adjacent edges.
    /// Measuring an area instead of one pixel also accounts for monochromatic grain.
    private func sample(_ colors: [RGB], _ parameters: SCImageRenderer.Parameters) -> [RGB] {
        let width = colors.count * 48
        let height = 48
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        var row = [UInt8]()
        for color in colors {
            for _ in 0..<48 {
                row += [UInt8(color.red), UInt8(color.green), UInt8(color.blue), 255]
            }
        }
        let data = Data(Array(repeating: row, count: height).joined())
        let chart = CIImage(bitmapData: data, bytesPerRow: width * 4,
                            size: CGSize(width: width, height: height), format: .RGBA8, colorSpace: space)
        let output = SCImageRenderer.render(chart, parameters)
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        bytes.withUnsafeMutableBytes { buffer in
            SCImageRenderer.context.render(output, toBitmap: buffer.baseAddress!, rowBytes: width * 4,
                                           bounds: chart.extent, format: .RGBA8, colorSpace: space)
        }
        return colors.indices.map { index in
            var r = 0, g = 0, b = 0
            for y in 16..<32 {
                for x in 16..<32 {
                    let offset = (y * width + index * 48 + x) * 4
                    r += Int(bytes[offset])
                    g += Int(bytes[offset + 1])
                    b += Int(bytes[offset + 2])
                }
            }
            return (r / 256, g / 256, b / 256)
        }
    }

    func testEveryLookPreservesShadowAndHighlightSeparation() {
        let ramp = [0, 16, 32, 64, 96, 128, 160, 192, 224, 240, 255].map { ($0, $0, $0) }
        for template in SCFilterTemplate.templates {
            let tones = sample(ramp, template.parameters).map { ($0.red + $0.green + $0.blue) / 3 }
            for (a, b) in zip(tones, tones.dropFirst()) {
                XCTAssertGreaterThan(b - a, 2, "\(template.name) — \(tones)")
            }
        }
    }

    func testSkinSwatchesKeepWarmHueAndRedDetail() {
        let skins: [RGB] = [(130, 77, 58), (202, 143, 115), (242, 203, 179)]
        for template in SCFilterTemplate.templates where template.type != .blackAndWhite {
            for color in sample(skins, template.parameters) {
                XCTAssertGreaterThan(color.red, color.green, template.name)
                XCTAssertGreaterThan(color.green + 2, color.blue, template.name)
                XCTAssertLessThan(color.red, 254, template.name)
            }
        }
    }

    func testPositiveExposureNeverReversesHighlightsAtHighContrast() {
        let ramp = [96, 128, 160, 192, 224, 255].map { ($0, $0, $0) }
        let result = sample(ramp, .init(contrast: 4, exposure: 3))
        for color in result { XCTAssertGreaterThan(color.green, 235) }
    }

    func testPresetRoundTripRetainsAllEditableValues() {
        for template in SCFilterTemplate.templates {
            let values = template.toParameters()
            let saved = SCFilterTemplate.customTemplate(name: "副本", parameters: values)
            XCTAssertEqual(saved.toParameters(), values)
        }
    }
}
