import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers

extension PhotoPipelineTests {
    static func portraitJPEG(_ image: CGImage, orientation: Int = 1) throws -> Data {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw PhotoPipelineError.message("Could not create portrait fixture JPEG")
        }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.98,
                                                       kCGImagePropertyOrientation: orientation] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw PhotoPipelineError.message("Could not write portrait fixture") }
        return data as Data
    }

    static func testPortrait(_ processor: ImageProcessingService) async throws {
        let context = CIContext(options: [.workingColorSpace: FilterEngine.colorSpace, .outputColorSpace: FilterEngine.colorSpace])
        func pixel(_ image: CIImage, x: Double, y: Double) -> [UInt8] {
            var result = [UInt8](repeating: 0, count: 4)
            context.render(image, toBitmap: &result, rowBytes: 4,
                           bounds: CGRect(x: floor(x), y: floor(y), width: 1, height: 1), format: .RGBA8, colorSpace: FilterEngine.colorSpace)
            return result
        }
        let skin = CIImage(color: CIColor(red: 0.6, green: 0.4, blue: 0.3)).cropped(to: CGRect(x: 0, y: 0, width: 256, height: 256))
        func hole(_ x: Double, _ y: Double) -> [PortraitPoint] {
            [PortraitPoint(x: x - 0.035, y: y - 0.02), PortraitPoint(x: x + 0.035, y: y - 0.02),
             PortraitPoint(x: x + 0.035, y: y + 0.02), PortraitPoint(x: x - 0.035, y: y + 0.02)]
        }
        let face = PortraitFace(x: 0.15, y: 0.1, width: 0.7, height: 0.8,
                                protectedRegions: [hole(0.35, 0.68), hole(0.65, 0.68), hole(0.5, 0.3)])
        let settings = PortraitSettings(isEnabled: true, smoothing: 0.5, brightness: 0.7, warmth: 0.3, rosiness: 0.4)
        let result = try PortraitRenderer.apply(skin, settings: settings, faces: [face])
        try check(pixel(result, x: 12, y: 12) == pixel(skin, x: 12, y: 12), "portrait processing leaves the background untouched")
        try check(pixel(result, x: 0.35 * 256, y: 0.68 * 256) == pixel(skin, x: 0.35 * 256, y: 0.68 * 256),
                  "protected eye coordinates use upright bottom-left image coordinates")
        try check(pixel(result, x: 0.5 * 256, y: 0.3 * 256) == pixel(skin, x: 0.5 * 256, y: 0.3 * 256), "lips are protected")
        try check(pixel(result, x: 0.32 * 256, y: 0.46 * 256) != pixel(skin, x: 0.32 * 256, y: 0.46 * 256),
                  "skin inside the face is actually changed")
        for components: [Double] in [[0.27, 0.16, 0.10], [0.6, 0.4, 0.3], [0.85, 0.66, 0.54]] {
            let patch = CIImage(color: CIColor(red: components[0], green: components[1], blue: components[2]))
                .cropped(to: skin.extent)
            let adjusted = try PortraitRenderer.apply(patch, settings: settings, faces: [face])
            try check(pixel(adjusted, x: 82, y: 118) != pixel(patch, x: 82, y: 118), "skin confidence accepts different skin luminances")
        }
        let bounded = PortraitSettings(isEnabled: true, smoothing: 4, brightness: .nan, warmth: -4, rosiness: .infinity).safe
        try check(bounded.smoothing == 1 && bounded.brightness == 0 && bounded.warmth == -1 && bounded.rosiness == 0,
                  "invalid beauty controls are safely bounded")
        let fixture = URL(fileURLWithPath: "Tests/Fixtures/astronaut.png")
        let fixtureData = try Data(contentsOf: fixture)
        let detected = try PortraitFaceDetector.detect(fixtureData)
        try check(!detected.isEmpty && detected.allSatisfy(\.isValid), "Vision detects real fixture faces and feature exclusions")
        let source = try portraitJPEG(decodedImage(fixture))
        let original = try await processor.renderPreview(source, settings: FilterSettings(), lut: nil)
        let bypass = try await processor.renderPreview(source, settings: FilterSettings(), lut: nil, portrait: PortraitSettings())
        let zero = PortraitSettings(isEnabled: true, smoothing: 0, brightness: 0, warmth: 0, rosiness: 0)
        let zeroResult = try await processor.renderPreview(source, settings: FilterSettings(), lut: nil, portrait: zero)
        try check(pixels(original.image) == pixels(bypass.image) && pixels(original.image) == pixels(zeroResult.image),
                  "off and zero strength give exact portrait bypass")
        let noFace = try jpeg(width: 160, height: 100)
        let noFaceOriginal = try await processor.renderPreview(noFace, settings: FilterSettings(), lut: nil)
        let noFaceResult = try await processor.renderPreview(noFace, settings: FilterSettings(), lut: nil, portrait: settings)
        try check(noFaceResult.portraitFaceCount == 0 && pixels(noFaceOriginal.image) == pixels(noFaceResult.image),
                  "no face produces an exact bypass rather than a global beauty filter")
        let auto = AutoToneProfile(exposureEV: 0.12)
        let before = try await processor.renderPreview(source, settings: FilterSettings(preset: .warm), lut: nil, autoTone: auto, portrait: settings)
        let look = CaptureLook(recipe: FilterRecipe(settings: FilterSettings(preset: .warm), lut: nil, autoTone: auto, portrait: settings),
                               referenceFrame: before)
        var futureSettings = settings
        futureSettings.brightness = 0
        futureSettings.warmth = -1
        let photo = try await processor.processPhoto(source, filename: "portrait.jpg", look: look)
        try check(photo.portrait == settings && photo.portraitFaceCount > 0 && look.recipe.portrait != futureSettings,
                  "portrait export locks settings even when the live UI changes")
        let a = pixels(before.image), b = pixels(decodedImage(photo.filteredURL))
        let error = zip(a, b).enumerated().filter { $0.offset % 4 != 3 }.reduce(0) { $0 + abs(Int($1.element.0) - Int($1.element.1)) }
        try check(Double(error) / Double(a.count / 4 * 3) < 2.5, "portrait/auto/LUT preview and export match within JPEG tolerance")
        let retained = try Data(contentsOf: photo.originalURL)
        try check(retained == source, "portrait retouch preserves exact original bytes")
        let record = try JSONSerialization.jsonObject(with: Data(contentsOf: photo.filteredURL.deletingPathExtension().appendingPathExtension("json"))) as! [String: Any]
        let saved = try JSONDecoder().decode(PortraitSettings.self, from: JSONSerialization.data(withJSONObject: record["portrait"]!))
        try check(saved == settings && record["portraitAlgorithmVersion"] as? Int == 1, "recorded portrait recipe is reproducible")
        let largeContext = CGContext(data: nil, width: 6000, height: 4000, bitsPerComponent: 8, bytesPerRow: 6000 * 4,
                                     space: FilterEngine.colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        largeContext.setFillColor(CGColor(gray: 0.25, alpha: 1)); largeContext.fill(CGRect(x: 0, y: 0, width: 6000, height: 4000))
        largeContext.draw(decodedImage(fixture), in: CGRect(x: 1000, y: 0, width: 4000, height: 4000))
        let largeSource = try portraitJPEG(largeContext.makeImage()!)
        let largePhoto = try await processor.processPhoto(largeSource, filename: "24MP-portrait.jpg",
                        look: CaptureLook(recipe: FilterRecipe(settings: FilterSettings(), lut: nil, portrait: settings)))
        try check(largePhoto.width == 6000 && largePhoto.height == 4000 && largePhoto.portraitFaceCount > 0,
                  "24MP portrait is processed at original dimensions with full-image face localisation")
        print("PASS: portrait ROI/eye/lip protection, multiple skin luminances, Vision landmarks, exact bypass, locked settings, preview/export parity and 24MP original preservation")
    }
}
