import Foundation
import CoreImage
import CoreGraphics

extension PhotoPipelineTests {
    static func testAutoTone(_ processor: ImageProcessingService) async throws -> AutoToneProfile {
        func estimate(_ levels: [Int]) throws -> AutoToneProfile {
            let rgba = levels.flatMap { [UInt8($0), UInt8($0), UInt8($0), 255] }
            return try AutoToneEstimator.estimate(rgba: rgba, width: levels.count, height: 1)
        }
        for level in [0, 128, 255] {
            let profile = try estimate([Int](repeating: level, count: 128))
            try check(profile == .identity,
                      "uniform black, grey and white frames are not blindly normalized")
        }
        let dark = try estimate((0..<256).map { 18 + $0 / 3 })
        let night = try estimate((0..<256).map { $0 / 5 })
        let snow = try estimate((0..<256).map { 185 + $0 / 4 })
        let faded = try estimate((0..<256).map { 70 + $0 / 2 })
        try check(dark.exposureEV > 0, "underexposed textured scene receives positive exposure")
        try check(night.exposureEV <= 0.3 && night.shadows == 0, "low-key scene does not get aggressive shadow lifting")
        try check(snow.exposureEV >= -0.12 && snow.blacks == 0, "high-key scene remains high key")
        try check(faded.blacks > 0 && faded.whites > 0, "faded scene receives bounded toe and shoulder contrast")
        try reject("invalid analysis dimensions") {
            _ = try AutoToneEstimator.estimate(rgba: [], width: 0, height: 10)
        }
        let active = AutoToneProfile(exposureEV: 0.4, blacks: 0.018, whites: 0.025, shadows: 0.035, highlights: 0.04)
        for profile in [active, active.scaled(by: 0.7), AutoToneProfile(exposureEV: -0.45, blacks: 0.025, whites: 0.035)] {
            var previous = -1.0
            for i in 0...1024 {
                let v = Double(i) / 1024, tone = profile.tone(v)
                try check(tone >= previous - 0.0000001 && tone >= 0 && tone <= 1, "tone curve stays monotone and bounded")
                previous = tone
                let rgb = profile.rgb(v, v, v)
                try check(abs(rgb[0] - rgb[1]) < 0.000001 && abs(rgb[1] - rgb[2]) < 0.000001,
                          "neutral input stays neutral before LUT interpolation")
            }
        }
        try check(active.tone(0) == 0 && active.tone(1) == 1, "curve retains absolute black and white")
        try check(active.rgb(1, 1, 1)[0] > 0.9999, "positive auto exposure protects white without greying it")
        try check(active.scaled(by: 0).isIdentity, "zero strength is an exact bypass")
        let sanitized = AutoToneProfile(exposureEV: .nan, blacks: -1, whites: .infinity, shadows: 10, highlights: 10).safe
        try check(sanitized.exposureEV == 0 && sanitized.blacks == 0 && sanitized.whites == 0
                  && sanitized.shadows <= 0.045 && sanitized.highlights <= 0.055, "invalid parameters are bounded")

        var tracker = AutoToneTracker()
        try check(tracker.shouldAnalyze(at: 10), "first frame may be analyzed immediately")
        tracker.beginAttempt(at: 10)
        try check(!tracker.shouldAnalyze(at: 10.74) && tracker.shouldAnalyze(at: 10.75),
                  "analysis, including a failed attempt, is capped at one every 750 ms")
        tracker.accept(active)
        let capture = FilterRecipe(settings: FilterSettings(), lut: nil, autoTone: tracker.profile)
        tracker.accept(AutoToneProfile(exposureEV: -0.4))
        try check(tracker.profile!.exposureEV > -0.4 && tracker.profile!.exposureEV < active.exposureEV,
                  "subsequent scene estimates adapt gradually")
        try check(capture.autoTone == active, "a capture's auto profile is immutable when live estimation changes")
        tracker.reset()
        try check(tracker.profile == nil && tracker.shouldAnalyze(at: 10.1), "new session does not inherit old scene estimates")
        let encoded = try JSONEncoder().encode(active)
        let decoded = try JSONDecoder().decode(AutoToneProfile.self, from: encoded)
        try check(decoded == active, "exact auto parameters round-trip")

        let data = try jpeg(width: 1280, height: 800)
        let analysis = try await processor.analyzeAutoTone(data)
        try check(max(analysis.width, analysis.height) <= 320 && analysis.width * analysis.height <= 102400,
                  "analysis reads a bounded thumbnail instead of a full-size photo")
        let before = try await processor.renderPreview(data, settings: FilterSettings(), lut: nil)
        let zero = try await processor.renderPreview(data, settings: FilterSettings(), lut: nil, autoTone: active.scaled(by: 0))
        try check(pixels(before.image) == pixels(zero.image), "zero auto strength preserves the old rendered pixels exactly")
        let after = try await processor.renderPreview(data, settings: FilterSettings(), lut: nil, autoTone: active)
        try check(pixels(before.image) != pixels(after.image), "automatic tone actually changes output pixels")
        let began = ProcessInfo.processInfo.systemUptime
        let cube = active.cubeData()
        let milliseconds = (ProcessInfo.processInfo.systemUptime - began) * 1000
        try check(cube.count == 33 * 33 * 33 * 4 * MemoryLayout<Float>.size, "bounded cached automatic LUT size")
        print(String(format: "BENCH (macOS runner, not iPhone): 320px analysis %.1f ms; 33-point auto LUT %.1f ms", analysis.milliseconds, milliseconds))
        print("PASS: bounded automatic exposure/curves, high/low-key guards, neutral colours, exact bypass, cadence/smoothing and captured-profile isolation")
        return active
    }
}
