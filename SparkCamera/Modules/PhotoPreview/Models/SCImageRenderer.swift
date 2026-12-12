import UIKit
import CoreImage
import ImageIO

/// CIContext is thread safe. Intermediate textures are not useful across different photographs.
enum SCImageRenderer {
    typealias Parameters = SCFilterTemplate.FilterParameters
    static let context = CIContext(options: [.cacheIntermediates: false])
    static let exportQueue = DispatchQueue(label: "camera.export", qos: .userInitiated)
    private static let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!

    static func render(_ input: CIImage, _ p: Parameters) -> CIImage {
        let rect = input.extent
        let scale = max(rect.width, rect.height) / 1600
        var image = input
        if p.exposure != 0 {
            image = image.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: p.exposure])
        }
        if p.shadows != 0 || p.highlights != 1 {
            image = image.applyingFilter("CIHighlightShadowAdjust", parameters: [
                "inputShadowAmount": p.shadows * 0.6, "inputHighlightAmount": 1 - (1 - p.highlights) * 0.7,
                kCIInputRadiusKey: 3 * scale
            ])
        }
        // Exposure and lighting operate in linear light. Apply contrast around perceptual
        // mid-gray so film presets retain detail well below 18% reflectance.
        if p.contrast != 1 || p.saturation != 1 || p.brightness != 0 {
            image = image.applyingFilter("CILinearToSRGBToneCurve")
                .applyingFilter("CIColorControls", parameters: [
                    kCIInputBrightnessKey: p.brightness * 0.45,
                    kCIInputContrastKey: sqrt(p.contrast),
                    kCIInputSaturationKey: p.saturation
                ])
                .applyingFilter("CISRGBToneCurveToLinear")
        }
        if p.red != 1 || p.green != 1 || p.blue != 1 {
            image = image.applyingFilter("CIColorMatrix", parameters: [
                "inputRVector": CIVector(x: p.red, y: 0, z: 0, w: 0),
                "inputGVector": CIVector(x: 0, y: p.green, z: 0, w: 0),
                "inputBVector": CIVector(x: 0, y: 0, z: p.blue, w: 0)
            ])
        }
        if p.sharpness > 0 || p.edgeStrength > 0 {
            image = image.clampedToExtent().applyingFilter("CIUnsharpMask", parameters: [
                kCIInputRadiusKey: (1.5 + p.edgeStrength * 2) * scale,
                kCIInputIntensityKey: 0.45 * p.sharpness + 0.35 * p.edgeStrength
            ]).cropped(to: rect)
        }
        if p.blur > 0 {
            image = image.clampedToExtent().applyingGaussianBlur(sigma: p.blur * scale).cropped(to: rect)
        }
        if p.glow > 0 {
            image = image.clampedToExtent().applyingFilter("CIBloom", parameters: [
                kCIInputRadiusKey: 16 * scale, kCIInputIntensityKey: p.glow
            ]).cropped(to: rect)
        }
        if p.grain > 0, let noise = CIFilter(name: "CIRandomGenerator")?.outputImage {
            let amount = p.grain * 0.2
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

    static func jpeg(_ source: SCPhotoSource, parameters: Parameters) throws -> Data {
        if parameters == Parameters(), source.isJPEG, !source.isCropped { return source.data }
        guard let input = CIImage(data: source.data, options: [.applyOrientationProperty: true]) else {
            throw SCError.error("无法解码原始照片。")
        }
        let crop = SCPhotoSource.crop(in: input.extent.size, aspect: source.aspect)
        // ImageIO crops from the top, while Core Image uses the lower left origin.
        // Mirror the y coordinate even when the discarded number of rows is odd.
        let origin = CGRect(x: input.extent.minX + crop.minX, y: input.extent.maxY - crop.maxY,
                            width: crop.width, height: crop.height)
        let base = input.cropped(to: origin).transformed(by: .init(translationX: -origin.minX, y: -origin.minY))
        let output = render(base, parameters).settingProperties([kCGImagePropertyOrientation as String: 1])
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        guard let data = context.jpegRepresentation(of: output, colorSpace: sRGB, options: [quality: 0.96]) else {
            throw SCError.error("无法生成全尺寸照片，请释放一些存储空间后重试。")
        }
        return data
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
