import UIKit
import CoreImage
import ImageIO

/// CIContext is thread safe. Intermediate textures are not useful across different photographs.
enum SCImageRenderer {
    typealias Parameters = SCFilterTemplate.FilterParameters
    static let context = CIContext(options: [.cacheIntermediates: false])
    static let exportQueue = DispatchQueue(label: "camera.export", qos: .userInitiated)
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    /// Convert four ordered Bézier control points into Core Image polynomial coefficients.
    /// Contrast above unity changes the slope through middle gray while keeping detail at both ends.
    private static func curve(_ p: Parameters, gain: CGFloat) -> CIVector {
        let tint = sqrt(max(0, gain))
        let shadow = p.shadows
        let highlight = 1 - p.highlights
        let fade = max(0, 1 - p.contrast) * 0.5
        let slope = 1 / (3 * max(1, p.contrast))

        // Lifted blacks receive a small complementary tint. Let the shoulder taper channel
        // gain towards paper white rather than clipping the strongest colour first.
        let black = fade + shadow * max(0, 0.065 - 0.68 * (tint - 1))
        let white = 1 - fade - highlight * 0.09
        let span = white - black
        let a = black * tint
        let d = white * tint + (1 - tint) * min(1, tint) * highlight * 0.8
        let bend = 1 - 3 * slope
        let split = (tint - 1) * shadow * highlight * bend * bend * 3.6
        let b = max(a, min(d, (black + span * slope + shadow * 0.18 - split) * tint))
        let c = max(b, min(d, (white - span * slope - highlight * 0.14) * tint))
        return CIVector(x: a + p.brightness * 0.45, y: 3 * (b - a),
                        z: 3 * (c - 2 * b + a), w: d - 3 * c + 3 * b - a)
    }

    static func render(_ input: CIImage, _ p: Parameters) -> CIImage {
        let rect = input.extent
        let scale = max(rect.width, rect.height) / 1600
        var image = input
        if p.exposure != 0 {
            image = image.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: p.exposure])
        }
        if p.contrast != 1 || p.saturation != 1 || p.brightness != 0 ||
            p.shadows != 0 || p.highlights != 1 || p.red != 1 || p.green != 1 || p.blue != 1 {
            // Grade in perceptual space. A single cubic per channel handles the toe, midtones,
            // shoulder and tint, without a spatial shadow mask or halos on high-contrast edges.
            image = image.applyingFilter("CILinearToSRGBToneCurve")
            if p.saturation < 1 {
                image = image.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: p.saturation])
            } else if p.saturation > 1 {
                // Vibrance favours less saturated areas and avoids pushing skin tones into red.
                image = image.applyingFilter("CIVibrance", parameters: ["inputAmount": p.saturation - 1])
            }
            // Keep overexposed and wide-gamut pixels in the monotone [0, 1] spline domain.
            // Beyond it a cubic S-curve would reverse highlights as exposure increases.
            image = image.applyingFilter("CIColorClamp").applyingFilter("CIColorPolynomial", parameters: [
                "inputRedCoefficients": curve(p, gain: p.red),
                "inputGreenCoefficients": curve(p, gain: p.green),
                "inputBlueCoefficients": curve(p, gain: p.blue)
            ]).applyingFilter("CISRGBToneCurveToLinear")
        }
        if p.sharpness > 0 || p.edgeStrength > 0 {
            image = image.clampedToExtent().applyingFilter("CIUnsharpMask", parameters: [
                kCIInputRadiusKey: (1.5 + p.edgeStrength * 2) * scale,
                kCIInputIntensityKey: 0.32 * p.sharpness + 0.25 * p.edgeStrength
            ]).cropped(to: rect)
        }
        if p.blur > 0 {
            image = image.clampedToExtent().applyingGaussianBlur(sigma: p.blur * scale).cropped(to: rect)
        }
        if p.glow > 0 {
            image = image.clampedToExtent().applyingFilter("CIBloom", parameters: [
                kCIInputRadiusKey: 12 * scale, kCIInputIntensityKey: p.glow * 0.54
            ]).cropped(to: rect)
        }
        if p.grain > 0, let noise = CIFilter(name: "CIRandomGenerator")?.outputImage {
            let amount = p.grain * 0.15
            let channel = CIVector(x: amount, y: 0, z: 0, w: 0)
            let grain = noise.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                .cropped(to: rect).applyingFilter("CIColorMatrix", parameters: [
                    "inputRVector": channel, "inputGVector": channel, "inputBVector": channel,
                    "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0),
                    "inputBiasVector": CIVector(x: 0, y: 0, z: 0, w: amount)
                ])
            image = grain.applyingFilter("CISoftLightBlendMode", parameters: [kCIInputBackgroundImageKey: image])
        }
        return image.cropped(to: rect)
    }

    static func preview(_ input: CGImage, parameters: Parameters) -> CGImage? {
        if parameters == Parameters() { return input }
        let result = render(CIImage(cgImage: input), parameters)
        return context.createCGImage(result, from: result.extent, format: .RGBA8, colorSpace: sRGB)
    }

    static func jpeg(_ source: SCPhotoSource, parameters: Parameters, framing: SCFraming = SCFraming()) throws -> Data {
        try encode(source, parameters: parameters, framing: framing, options: SCExportOptions())
    }

    static func encode(_ source: SCPhotoSource, parameters: Parameters, framing: SCFraming,
                       options: SCExportOptions) throws -> Data {
        if options.canReuseOriginal(source, parameters: parameters, framing: framing) { return source.data }
        guard let input = CIImage(data: source.data, options: [.applyOrientationProperty: true]) else {
            throw SCError.error("无法解码原始照片。")
        }
        let captured = SCPhotoSource.crop(in: input.extent.size, aspect: source.aspect)
        let crop = framing.rect(in: captured.size).offsetBy(dx: captured.minX, dy: captured.minY)
        // ImageIO crops from the top, while Core Image uses the lower left origin.
        // Mirror the y coordinate even when the discarded number of rows is odd.
        let origin = CGRect(x: input.extent.minX + crop.minX, y: input.extent.maxY - crop.maxY,
                            width: crop.width, height: crop.height)
        let base = input.cropped(to: origin).transformed(by: .init(translationX: -origin.minX, y: -origin.minY))
        // Resize the oriented crop before running spatial effects. Their radii are relative
        // to output size, so a 2048px share never requires filtering the full 48MP image.
        let size = options.size(for: crop.size)
        let scaled: CIImage
        if size == crop.size {
            scaled = base
        } else {
            let sx = size.width / crop.width
            let sy = size.height / crop.height
            scaled = base.clampedToExtent().applyingFilter("CILanczosScaleTransform", parameters: [
                kCIInputScaleKey: sy, kCIInputAspectRatioKey: sx / sy
            ]).cropped(to: CGRect(origin: .zero, size: size))
        }
        let output = render(scaled, parameters).settingProperties([kCGImagePropertyOrientation as String: 1])
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        let compression = [quality: options.compression]
        switch options.format {
        case .jpeg:
            guard let data = context.jpegRepresentation(of: output, colorSpace: sRGB, options: compression) else {
                throw SCError.error("无法生成 JPEG，请尝试缩小输出尺寸。")
            }
            return data
        case .heif:
            guard SCExportOptions.Format.supportsHEIF,
                  let data = context.heifRepresentation(of: output, format: .RGBA8, colorSpace: sRGB, options: compression) else {
                throw SCError.error("当前设备无法生成这张 HEIF 照片，请切换到 JPEG 后重试。")
            }
            return data
        }
    }
}

/// At most one preview is rendering and one is pending. Never queue every slider event.
final class SCPreviewRenderer {
    private let queue = DispatchQueue(label: "camera.preview", qos: .userInitiated)
    private var pending: (() -> Void)?
    private var busy = false
    private var revision = 0

    func submit(_ input: CGImage, parameters: SCImageRenderer.Parameters, completion: @escaping (CGImage?) -> Void) {
        dispatchPrecondition(condition: .onQueue(.main))
        revision += 1
        let token = revision
        pending = { [weak self] in
            guard let self else { return }
            self.queue.async { [weak self] in
                let image = autoreleasepool { SCImageRenderer.preview(input, parameters: parameters) }
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    if self.revision == token { completion(image) }
                    self.busy = false
                    self.drain()
                }
            }
        }
        drain()
    }

    private func drain() {
        guard !busy, let next = pending else { return }
        busy = true
        pending = nil
        next()
    }
}
