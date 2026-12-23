import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Applies a bundled `LookPreset` filter recipe to a captured photo using Core Image.
///
/// The camera preview itself stays un-graded (so metering, focus and Vision overlays
/// see the true scene); the chosen look is baked into saved HEIF/JPEG captures. ProRAW
/// is never graded because the DNG's purpose is to keep raw sensor data intact.
enum PhotoGrader {
    /// Returns re-encoded image data in the same format (HEIF or JPEG), or `nil` if
    /// the image or any required stage cannot be processed.
    static func apply(recipe: FilterRecipe, to data: Data, format: CaptureFormat) -> Data? {
        guard format != .proRAW else { return nil }
        guard let input = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return nil }

        let extent = input.extent.integral
        guard !extent.isEmpty, extent.width.isFinite, extent.height.isFinite else { return nil }

        var image = input

        // 1. Exposure
        if abs(recipe.exposureEV) >= 0.005 {
            image = apply("CIExposureAdjust", to: image, parameters: ["inputEV": recipe.exposureEV]) ?? image
        }

        // 2. Brightness / contrast / saturation
        if abs(recipe.brightness) >= 0.002 || abs(recipe.contrast - 1) >= 0.005 || abs(recipe.saturation - 1) >= 0.005 {
            image = apply(
                "CIColorControls",
                to: image,
                parameters: [
                    "inputBrightness": recipe.brightness,
                    "inputContrast": recipe.contrast,
                    "inputSaturation": recipe.saturation
                ]
            ) ?? image
        }

        // 3. Vibrance
        if abs(recipe.vibrance) >= 0.005 {
            image = apply("CIVibrance", to: image, parameters: ["inputAmount": recipe.vibrance]) ?? image
        }

        // 4. Matte fade: lift blacks slightly while scaling the channels down.
        if recipe.fade > 0.001 {
            let scale = 1 - recipe.fade * 0.16
            let lift = recipe.fade * 0.045
            image = applyColorMatrix(
                to: image,
                redVector: (scale, 0, 0),
                greenVector: (0, scale, 0),
                blueVector: (0, 0, scale),
                bias: (lift, lift, lift)
            ) ?? image
        }

        // 5. Warmth and tint, implemented as additive channel biases so behavior is
        //    predictable and independent of white-point conventions.
        if abs(recipe.warmth) > 0.001 || abs(recipe.tint) > 0.001 {
            var rBias = 0.0
            var gBias = 0.0
            var bBias = 0.0

            let warmth = recipe.warmth
            rBias += 0.075 * warmth
            gBias += 0.022 * warmth
            bBias -= 0.070 * warmth

            let tint = recipe.tint
            if tint >= 0 {
                rBias += 0.040 * tint
                bBias += 0.040 * tint
                gBias -= 0.045 * tint
            } else {
                rBias += 0.025 * tint
                bBias += 0.025 * tint
                gBias -= 0.060 * tint
            }

            image = applyColorMatrix(
                to: image,
                redVector: (1, 0, 0),
                greenVector: (0, 1, 0),
                blueVector: (0, 0, 1),
                bias: (rBias, gBias, bBias)
            ) ?? image
        }

        // 6. Highlight bloom
        if recipe.bloom > 0.01 {
            image = apply(
                "CIBloom",
                to: image,
                parameters: ["inputRadius": 12.0, "inputIntensity": recipe.bloom * 0.75]
            ) ?? image
        }

        // 7. Vignette
        if recipe.vignette > 0.01 {
            image = apply(
                "CIVignette",
                to: image,
                parameters: ["inputIntensity": recipe.vignette * 0.85, "inputRadius": 1.7]
            ) ?? image
        }

        // 8. Film grain (soft-light blend with monochrome noise)
        if recipe.grain > 0.01, let grained = applyGrain(to: image, amount: recipe.grain, extent: extent) {
            image = grained
        }

        // 9. Clamp and crop back to the photo bounds.
        image = apply(
            "CIColorClamp",
            to: image,
            parameters: [
                "inputMinComponents": CIVector(x: 0, y: 0, z: 0, w: 1),
                "inputMaxComponents": CIVector(x: 1, y: 1, z: 1, w: 1)
            ]
        ) ?? image
        image = image.cropped(to: extent)

        let context = CIContext(options: [.useSoftwareRenderer: false])
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let cgImage = context.createCGImage(image, from: extent, format: .RGBA8, colorSpace: colorSpace) else {
            return nil
        }

        return encode(cgImage, format: format)
    }

    // MARK: - Filter helpers

    private static func apply(_ name: String, to image: CIImage, parameters: [String: Any]) -> CIImage? {
        guard let filter = CIFilter(name: name) else { return nil }
        filter.setValue(image, forKey: kCIInputImageKey)
        for (key, value) in parameters {
            filter.setValue(value, forKey: key)
        }
        return filter.outputImage
    }

    private static func applyColorMatrix(
        to image: CIImage,
        redVector: (CGFloat, CGFloat, CGFloat),
        greenVector: (CGFloat, CGFloat, CGFloat),
        blueVector: (CGFloat, CGFloat, CGFloat),
        bias: (CGFloat, CGFloat, CGFloat)
    ) -> CIImage? {
        let parameters: [String: Any] = [
            "inputRVector": CIVector(x: redVector.0, y: redVector.1, z: redVector.2, w: 0),
            "inputGVector": CIVector(x: greenVector.0, y: greenVector.1, z: greenVector.2, w: 0),
            "inputBVector": CIVector(x: blueVector.0, y: blueVector.1, z: blueVector.2, w: 0),
            "inputAVector": CIVector(x: 0, y: 0, z: 0, w: 1),
            "inputBiasVector": CIVector(x: bias.0, y: bias.1, z: bias.2, w: 0)
        ]
        return apply("CIColorMatrix", to: image, parameters: parameters)
    }

    private static func applyGrain(to image: CIImage, amount: Double, extent: CGRect) -> CIImage? {
        guard let noise = CIFilter(name: "CIRandomGenerator")?.outputImage?.cropped(to: extent) else {
            return nil
        }
        let contrast = 0.25 + amount * 1.05
        guard let monochrome = apply(
            "CIColorControls",
            to: noise,
            parameters: [
                "inputSaturation": 0.0,
                "inputContrast": contrast,
                "inputBrightness": 0.0
            ]
        )?.cropped(to: extent),
        let softLight = CIFilter(name: "CISoftLightBlendMode") else {
            return nil
        }
        softLight.setValue(monochrome, forKey: kCIInputImageKey)
        softLight.setValue(image, forKey: kCIInputBackgroundImageKey)
        return softLight.outputImage?.cropped(to: extent)
    }

    private static func encode(_ image: CGImage, format: CaptureFormat) -> Data? {
        let type: UTType = format == .heif ? .heic : .jpeg
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            data,
            type.identifier as CFString,
            1,
            nil
        ) else {
            return nil
        }
        let options: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.94]
        CGImageDestinationAddImage(destination, image, options as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
