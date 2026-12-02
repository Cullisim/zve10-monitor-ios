import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import UniformTypeIdentifiers

@main
struct PhotoPipelineTests {
    static func check(_ condition: @autoclosure () -> Bool, _ message: String) throws {
        if !condition() { throw PhotoPipelineError.message("TEST FAILED: " + message) }
    }

    static func reject(_ message: String, _ operation: () throws -> Void) throws {
        do { try operation() }
        catch { return }
        throw PhotoPipelineError.message("TEST FAILED: expected rejection: " + message)
    }

    static func cube(inverted: Bool = false) -> Data {
        var lines = ["TITLE \"Test Cube\"", "LUT_3D_SIZE 2", "DOMAIN_MIN 0 0 0", "DOMAIN_MAX 1 1 1"]
        for blue in 0...1 {
            for green in 0...1 {
                for red in 0...1 {
                    let values = [red, green, blue].map { inverted ? 1 - $0 : $0 }
                    lines.append(values.map(String.init).joined(separator: " "))
                }
            }
        }
        return Data(lines.joined(separator: "\n").utf8)
    }

    static func jpeg(width: Int, height: Int, orientation: Int = 1, space: CGColorSpace? = nil) throws -> Data {
        let colorSpace = space ?? CGColorSpace(name: CGColorSpace.sRGB)!
        let bitmap = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                               bytesPerRow: width * 4, space: colorSpace, bitmapInfo: bitmap)!
        let colors = [CGColor(colorSpace: colorSpace, components: [0.1, 0.25, 0.65, 1])!,
                      CGColor(colorSpace: colorSpace, components: [0.75, 0.45, 0.2, 1])!] as CFArray
        let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0, 1])!
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        let data = NSMutableData()
        let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, [
            kCGImageDestinationLossyCompressionQuality: 0.98,
            kCGImagePropertyOrientation: orientation,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifISOSpeedRatings: [100],
                                           kCGImagePropertyExifExposureTime: 0.008],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFMake: "SONY", kCGImagePropertyTIFFModel: "ZV-E10"]
        ] as CFDictionary)
        try check(CGImageDestinationFinalize(destination), "fixture JPEG encoding")
        return data as Data
    }

    static func properties(_ url: URL) -> [String: Any] {
        let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
        return CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as! [String: Any]
    }

    static func append(_ value: UInt64, bytes: Int, to data: inout Data) {
        for byte in 0..<bytes { data.append(UInt8(truncatingIfNeeded: value >> (byte * 8))) }
    }

    static func hasRetainedFailure(in folder: URL) throws -> Bool {
        let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)!
        for case let url as URL in enumerator where url.lastPathComponent == "original.arw" {
            if try Data(contentsOf: url) == Data([1, 2, 3]) { return true }
        }
        return false
    }

    static func testProtocol() throws {
        var info = Data(repeating: 0, count: 52)
        func set(_ value: UInt64, _ offset: Int, _ bytes: Int) {
            for byte in 0..<bytes { info[offset + byte] = UInt8(truncatingIfNeeded: value >> (byte * 8)) }
        }
        set(0x3801, 4, 2); set(123456, 8, 4); set(6000, 26, 4); set(4000, 30, 4)
        let name = Array("DSC01234.JPG".utf16)
        info.append(UInt8(name.count + 1))
        for unit in name + [0] { append(UInt64(unit), bytes: 2, to: &info) }
        let parsed = try PhotoObjectInfo(data: info)
        try check(parsed.byteCount == 123456 && parsed.width == 6000 && parsed.height == 4000, "PTP full-image fields, not thumbnail fields")
        try check(parsed.filename == "DSC01234.JPG", "PTP filename")
        try reject("truncated object info") { _ = try PhotoObjectInfo(data: info.dropLast()) }

        var props = Data(repeating: 0, count: 8)
        // Read-only UINT16 queue property, one photo ready.
        append(0xD215, bytes: 2, to: &props); append(4, bytes: 2, to: &props)
        props.append(contentsOf: [0, 2]); append(0, bytes: 2, to: &props); append(0x8001, bytes: 2, to: &props); props.append(0)
        // Sony mode-300 enum: supported list followed by settable list.
        append(0xD222, bytes: 2, to: &props); append(4, bytes: 2, to: &props)
        props.append(contentsOf: [1, 1]); append(16, bytes: 2, to: &props); append(17, bytes: 2, to: &props); props.append(2)
        for _ in 0..<2 {
            append(3, bytes: 2, to: &props)
            for value: UInt64 in [1, 16, 17] { append(value, bytes: 2, to: &props) }
        }
        append(0xD268, bytes: 2, to: &props); append(2, bytes: 2, to: &props)
        props.append(contentsOf: [1, 1, 1, 1, 2])
        for _ in 0..<2 { append(2, bytes: 2, to: &props); props.append(contentsOf: [1, 2]) }
        let records = try SonyPropertyRecord.decode(props)
        try check(records.count == 3 && records[0].current == 0x8001, "Sony transfer queue parsed without scanning arbitrary bytes")
        try check(records[1].choices == [1, 16, 17] && records[2].current == 1, "Sony save settings and enum boundaries")
        try reject("truncated Sony enum") { _ = try SonyPropertyRecord.decode(props.dropLast()) }
        print("PASS: bounded PTP original-photo metadata and Sony transfer properties")
    }

    static func testLUT() throws {
        let identity = try CubeLUT.parse(cube(), filename: "identity.cube")
        let invert = try CubeLUT.parse(cube(inverted: true), filename: "invert.cube")
        try check(identity.dimension == 2 && identity.rgba.count == 8 * 4 * 4, "LUT float RGBA size")
        try reject("missing cube samples") { _ = try CubeLUT.parse(Data("LUT_3D_SIZE 2\n0 0 0".utf8), filename: "bad.cube") }
        try reject("non-finite sample") { _ = try CubeLUT.parse(Data("LUT_3D_SIZE 2\nnan 0 0".utf8), filename: "bad.cube") }
        try reject("1D LUT") { _ = try CubeLUT.parse(Data("LUT_1D_SIZE 2".utf8), filename: "bad.cube") }
        guard let color = CIColor(red: 0.2, green: 0.4, blue: 0.7, alpha: 1, colorSpace: FilterEngine.colorSpace) else {
            throw PhotoPipelineError.message("Could not create sRGB test color")
        }
        let source = CIImage(color: color)
            .cropped(to: CGRect(x: 0, y: 0, width: 1, height: 1))
        let context = CIContext(options: [.workingColorSpace: FilterEngine.colorSpace])
        func pixel(_ image: CIImage) -> [UInt8] {
            var bytes: [UInt8] = [0, 0, 0, 0]
            context.render(image, toBitmap: &bytes, rowBytes: 4, bounds: image.extent, format: .RGBA8, colorSpace: FilterEngine.colorSpace)
            return bytes
        }
        let before = pixel(source)
        let identical = pixel(try FilterEngine.apply(FilterSettings(preset: .custom), lut: identity, to: source))
        let inverted = pixel(try FilterEngine.apply(FilterSettings(preset: .custom), lut: invert, to: source))
        let zero = pixel(try FilterEngine.apply(FilterSettings(preset: .custom, intensity: 0), lut: invert, to: source))
        for channel in 0..<3 {
            try check(abs(Int(before[channel]) - Int(identical[channel])) <= 2, "identity LUT channel order")
            try check(abs(255 - Int(before[channel]) - Int(inverted[channel])) <= 3, "non-identity LUT applies in sRGB")
            try check(before[channel] == zero[channel], "zero strength bypasses LUT")
        }
        print("PASS: LUT validation, channel order, color-space mapping, and strength")
    }

    static func pixels(_ image: CGImage) -> [UInt8] {
        var result = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = CIContext(options: [.workingColorSpace: FilterEngine.colorSpace])
        result.withUnsafeMutableBytes { bytes in
            context.render(CIImage(cgImage: image), toBitmap: bytes.baseAddress!, rowBytes: image.width * 4,
                           bounds: CGRect(x: 0, y: 0, width: image.width, height: image.height),
                           format: .RGBA8, colorSpace: FilterEngine.colorSpace)
        }
        return result
    }

    static func decodedImage(_ url: URL) -> CGImage {
        let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
        return CGImageSourceCreateImageAtIndex(source, 0, nil)!
    }

    static func testSaveTracking() throws {
        var tracker = PhotoSaveTracker()
        let key = "capture-1/filtered-1.jpg"
        try check(tracker.begin(key), "first automatic save may begin")
        try check(!tracker.begin(key), "manual save cannot duplicate an in-flight automatic save")
        tracker.finish(key, succeeded: false)
        try check(!tracker.isSaved(key) && tracker.begin(key), "permission or save failure remains retryable")
        tracker.finish(key, succeeded: true)
        try check(tracker.isSaved(key) && !tracker.begin(key), "successful export is not added to Photos twice")
        let restored = PhotoSaveTracker(savedIdentifiers: tracker.savedIdentifiers)
        try check(restored.isSaved(key), "successful save IDs survive app restart")
        print("PASS: automatic/manual save deduplication, failure retry, and saved-state persistence")
    }

    static func testBundledLUTs() throws -> [FilterPreset: CubeLUT] {
        let source = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/PhotoLooks.bundle")
        let library = try BundledLUTLibrary.load(from: source)
        try check(library.count == 16 && library.values.allSatisfy { $0.dimension == 33 }, "all sixteen 33-point JPEG LUTs load")
        try check(library.keys.filter(\.isFujiApproximation).count == 8, "eight Fuji approximations are bundled")
        try check(Set(library.values.map(\.rgba)).count == library.count, "bundled looks contain different transforms")
        let grouped = Set(FilterCategory.allCases.flatMap(\.presets))
        try check(grouped == Set(FilterPreset.allCases), "every preset is reachable from a filter category")

        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("LUT-integrity-" + UUID().uuidString)
        try FileManager.default.copyItem(at: source, to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        let target = copy.appendingPathComponent("ember-portrait.cube")
        var changed = try Data(contentsOf: target)
        changed.append(contentsOf: [10, 35, 32, 120])
        try changed.write(to: target)
        try reject("modified bundled LUT checksum") { _ = try BundledLUTLibrary.load(from: copy) }
        try Data(contentsOf: source.appendingPathComponent("ember-portrait.cube")).write(to: target)
        let manifest = copy.appendingPathComponent("Catalog.json")
        var catalog = try JSONSerialization.jsonObject(with: Data(contentsOf: manifest)) as! [String: Any]
        var entries = catalog["looks"] as! [[String: Any]]
        let index = entries.firstIndex { $0["preset"] as? String == "fujiChrome" }!
        entries[index]["license"] = "CC0-1.0"
        catalog["looks"] = entries
        try JSONSerialization.data(withJSONObject: catalog).write(to: manifest)
        try reject("MIT look incorrectly labelled as CC0") { _ = try BundledLUTLibrary.load(from: copy) }
        print("PASS: 16 distinct bundled LUTs, eight Fuji approximations, category coverage, integrity and provenance checks")
        return library
    }

    struct FujiReference: Decodable {
        let preset: FilterPreset
        let input: [CGFloat]
        let output: [Double]
    }

    static func testFujiReferenceColors(_ library: [FilterPreset: CubeLUT]) throws {
        let file = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/PhotoLooks.bundle/FujiReferencePixels.json")
        let samples = try JSONDecoder().decode([FujiReference].self, from: Data(contentsOf: file))
        try check(samples.count == 72 && Set(samples.map(\.preset)).count == 8, "upstream reference palette covers all eight Fuji looks")
        let context = CIContext(options: [.workingColorSpace: FilterEngine.colorSpace])
        for sample in samples {
            let color = CIColor(red: sample.input[0], green: sample.input[1], blue: sample.input[2], alpha: 1,
                                colorSpace: FilterEngine.colorSpace)!
            let source = CIImage(color: color).cropped(to: CGRect(x: 0, y: 0, width: 1, height: 1))
            let result = try FilterEngine.apply(FilterSettings(preset: sample.preset), lut: library[sample.preset], to: source)
            var pixel: [UInt8] = [0, 0, 0, 0]
            context.render(result, toBitmap: &pixel, rowBytes: 4, bounds: result.extent,
                           format: .RGBA8, colorSpace: FilterEngine.colorSpace)
            for channel in 0..<3 {
                let expected = Int((sample.output[channel] * 255).rounded())
                try check(abs(Int(pixel[channel]) - expected) <= 2,
                          "\(sample.preset.rawValue) channel \(channel) differs from the independent source-engine reference")
            }
            if sample.preset == .fujiAcros {
                try check(abs(Int(pixel[0]) - Int(pixel[1])) <= 1 && abs(Int(pixel[1]) - Int(pixel[2])) <= 1,
                          "ACROS approximation is monochrome at full strength")
            }
        }
        print("PASS: Core Image matches all 72 source-engine reference colours; ACROS stays monochrome")
    }

    static func testPreviewConsistency(_ processor: ImageProcessingService, library: [FilterPreset: CubeLUT],
                                       autoTone: AutoToneProfile? = nil) async throws {
        let invert = try CubeLUT.parse(cube(inverted: true), filename: "capture.cube")
        for colorSpace in [FilterEngine.colorSpace, CGColorSpace(name: CGColorSpace.adobeRGB1998)!] {
            let data = try jpeg(width: 320, height: 200, space: colorSpace)
            let thumbnails = try await processor.filterThumbnails(data, settings: FilterSettings(), lut: invert,
                                                                  bundledLUTs: library, autoTone: autoTone)
            try check(thumbnails.count == FilterPreset.allCases.count && thumbnails.values.allSatisfy { max($0.image.width, $0.image.height) <= 160 },
                      "live filter strip renders every preset at a bounded thumbnail size")
            let bundledPixels = library.keys.compactMap { thumbnails[$0] }.map { Data(pixels($0.image)) }
            try check(Set(bundledPixels).count == library.count, "each built-in thumbnail uses its own LUT instead of the selected/custom LUT")
            for preset in FilterPreset.allCases {
                var futureSettings = FilterSettings(preset: preset, intensity: 0.7, exposure: 0.25)
                let cube = preset == .custom ? invert : library[preset]
                let preview = try await processor.renderPreview(data, settings: futureSettings, lut: cube, autoTone: autoTone)
                let look = CaptureLook(recipe: FilterRecipe(settings: futureSettings, lut: cube, autoTone: autoTone),
                                       referenceFrame: preview, capturedAt: Date())
                // The user selects another look while this photo is transferring.
                futureSettings.preset = preset == .mono ? .warm : .mono
                futureSettings.intensity = 0.1
                futureSettings.exposure = -1
                let photo = try await processor.processPhoto(data, filename: "capture.jpg", look: look)
                try check(photo.settings == look.recipe.settings && photo.autoTone == autoTone
                          && photo.filterTitle == (preset == .custom ? invert.title : preset.title) + (autoTone == nil ? "" : " · 自动"),
                          "capture uses its immutable recipe after the UI changes")
                let before = pixels(preview.image), after = pixels(decodedImage(photo.filteredURL))
                try check(before.count == after.count, "preview/export reference dimensions")
                var error = 0
                for index in before.indices where index % 4 != 3 { error += abs(Int(before[index]) - Int(after[index])) }
                let meanError = Double(error) / Double(before.count / 4 * 3)
                try check(meanError < 2.5, "\(preset.rawValue): preview/export color error \(meanError) exceeds JPEG tolerance")
                guard let referenceURL = photo.referencePreviewURL else { throw PhotoPipelineError.message("TEST FAILED: missing capture reference") }
                try check(pixels(decodedImage(referenceURL)) == before, "saved capture reference preserves displayed pixels losslessly")
                let recipeData = try Data(contentsOf: photo.filteredURL.deletingPathExtension().appendingPathExtension("json"))
                let record = try JSONSerialization.jsonObject(with: recipeData) as! [String: Any]
                try check(record["preset"] as? String == preset.rawValue && record["outputColorSpace"] as? String == "sRGB", "recorded recipe and output profile")
                if let autoTone {
                    let automatic = try JSONDecoder().decode(AutoToneProfile.self, from: JSONSerialization.data(withJSONObject: record["autoTone"]!))
                    try check(automatic == autoTone && record["autoToneAlgorithmVersion"] as? Int == 1
                              && record["autoToneSource"] as? String == "locked-displayed-preview", "export records the exact displayed auto profile")
                } else { try check(record["autoTone"] == nil, "disabled auto leaves the legacy recipe unchanged") }
                if let cube, preset.usesLUT {
                    let cubeURL = photo.filteredURL.deletingPathExtension().appendingPathExtension("lut-rgba")
                    let retainedLUT = try Data(contentsOf: cubeURL)
                    try check(retainedLUT == cube.rgba, "capture freezes the exact LUT bytes for future reference")
                }
                if preset.bundledFilename != nil {
                    try check(record["lutLicense"] as? String == preset.bundledSource?.license
                              && record["lutSource"] as? String == preset.bundledSource?.url
                              && record["lutSourceCommit"] as? String == preset.bundledSource?.commit
                              && record["lutApproximation"] as? Bool == preset.isFujiApproximation
                              && record["bundledLUTFile"] as? String == preset.bundledFilename,
                              "bundled LUT source and identity are recorded with the export")
                }
            }
        }
        print("PASS: all \(FilterPreset.allCases.count) looks match preview/export for sRGB and Adobe RGB; auto \(autoTone == nil ? "OFF" : "ON"), capture reference and recipe remain fixed")
    }

    static func main() async throws {
        try testProtocol()
        try testCameraTelemetry()
        try testMonitorMotion()
        try await testPhotoReception()
        try testLUT()
        try testSaveTracking()
        let library = try testBundledLUTs()
        try testFujiReferenceColors(library)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ZVE10-pipeline-tests-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let processor = ImageProcessingService(documents: folder)
        try await testPreviewConsistency(processor, library: library)
        let automatic = try await testAutoTone(processor)
        try await testPortrait(processor)
        try await testPreviewConsistency(processor, library: library, autoTone: automatic)
        let source = try jpeg(width: 6000, height: 4000)
        let largeAnalysis = try await processor.analyzeAutoTone(source)
        try check(max(largeAnalysis.width, largeAnalysis.height) <= 320, "24MP analysis is independently downsampled")
        print(String(format: "BENCH (macOS runner): 24MP JPEG thumbnail analysis %.1f ms", largeAnalysis.milliseconds))
        let cameraLook = CaptureLook(recipe: FilterRecipe(settings: FilterSettings(preset: .fujiAstia), lut: library[.fujiAstia], autoTone: automatic),
                                     resolutionRequirement: .zve10(imageSize: 1, aspect: 1))
        let photo = try await processor.processPhoto(source, filename: "DSC00001.JPG", look: cameraLook,
                                                    expectedWidth: 6000, expectedHeight: 4000)
        try check(photo.width == 6000 && photo.height == 4000, "24 MP export must not use preview/screen size")
        let retainedOriginal = try Data(contentsOf: photo.originalURL)
        try check(retainedOriginal == source, "original bytes are retained")
        let output = properties(photo.filteredURL)
        try check(output[kCGImagePropertyPixelWidth as String] as? Int == 6000, "encoded JPEG pixel width")
        try check(output[kCGImagePropertyPixelHeight as String] as? Int == 4000, "encoded JPEG pixel height")
        let exif = output[kCGImagePropertyExifDictionary as String] as? [String: Any]
        try check(exif?[kCGImagePropertyExifISOSpeedRatings as String] as? [Int] == [100], "camera EXIF ISO preserved")
        print("PASS: 6000×4000 JPEG export, unchanged original file, and EXIF preservation")

        let smallTransfer = try jpeg(width: 1920, height: 1080)
        var rejected2M = false
        do {
            _ = try await processor.processPhoto(smallTransfer, filename: "2M.JPG", look: cameraLook,
                                                 expectedWidth: 1920, expectedHeight: 1080)
        } catch { rejected2M = error.localizedDescription.contains("ZV-E10") }
        try check(rejected2M, "matching PTP/JPEG 2M dimensions cannot bypass the independent camera-original size gate")
        let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)!
        var kept2M = false
        for case let url as URL in enumerator where url.lastPathComponent == "original.jpg" {
            if try Data(contentsOf: url) == smallTransfer {
                kept2M = true
                let files = try FileManager.default.contentsOfDirectory(at: url.deletingLastPathComponent(), includingPropertiesForKeys: nil)
                try check(files.count == 1, "failed size verification retains source only, never creates an export for Photos")
            }
        }
        try check(kept2M, "failed original-size verification still retains exact received bytes")
        print("PASS: 2M transfer rejected before export while original bytes are retained")

        let rotatedSource = try jpeg(width: 80, height: 40, orientation: 6)
        let rotated = try await processor.processPhoto(rotatedSource, filename: "portrait.jpg", settings: FilterSettings(preset: .mono), lut: nil)
        try check(rotated.width == 40 && rotated.height == 80, "EXIF orientation baked without downscaling")
        try check(properties(rotated.filteredURL)[kCGImagePropertyOrientation as String] as? Int == 1, "no double-rotation metadata")
        let repeated = try await processor.processPhoto(rotatedSource, filename: "portrait.jpg", settings: FilterSettings(preset: .clear), lut: nil,
                                                       existingOriginal: rotated.originalURL)
        try check(repeated.originalURL == rotated.originalURL && repeated.filteredURL != rotated.filteredURL, "reprocessing uses same original and a new export")
        let retainedPortrait = try Data(contentsOf: rotated.originalURL)
        try check(retainedPortrait == rotatedSource, "reprocessing preserves original bytes")
        print("PASS: portrait EXIF orientation and reprocessing from the original")

        var rejectedInvalidPhoto = false
        do {
            _ = try await processor.processPhoto(Data([1, 2, 3]), filename: "bad.arw", settings: FilterSettings(), lut: nil)
        } catch {
            rejectedInvalidPhoto = true
            try check(error.localizedDescription.contains("JPEG"), "RAW/invalid input gives actionable error")
        }
        try check(rejectedInvalidPhoto, "corrupt/RAW data must not be exported as JPEG")
        let retainedFailure = try hasRetainedFailure(in: folder)
        try check(retainedFailure, "received original is retained on processing failure")
        print("PASS: invalid/RAW inputs cannot masquerade as full-resolution JPEG; original retained")
        print("All photo pipeline tests passed.")
    }
}
