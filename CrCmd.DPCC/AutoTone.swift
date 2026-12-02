import Foundation

/// Original, conservative global tone estimation for ordinary sRGB JPEGs.
/// These controls are independent of Lightroom and do not change white balance.
nonisolated struct AutoToneProfile: Codable, Equatable, Sendable {
    static let algorithmVersion = 1
    static let identity = AutoToneProfile()
    var exposureEV: Double = 0
    var blacks: Double = 0
    var whites: Double = 0
    var shadows: Double = 0
    var highlights: Double = 0

    static func bounded(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        value.isFinite ? min(upper, max(lower, value)) : 0
    }
    var safe: Self {
        Self(exposureEV: Self.bounded(exposureEV, -0.65, 0.65),
             blacks: Self.bounded(blacks, 0, 0.025), whites: Self.bounded(whites, 0, 0.035),
             shadows: Self.bounded(shadows, 0, 0.045), highlights: Self.bounded(highlights, 0, 0.055))
    }
    var isIdentity: Bool { safe == Self.identity }
    func scaled(by strength: Double) -> Self {
        let p = safe, amount = Self.bounded(strength, 0, 1)
        return Self(exposureEV: p.exposureEV * amount, blacks: p.blacks * amount, whites: p.whites * amount,
                    shadows: p.shadows * amount, highlights: p.highlights * amount)
    }
    func blended(toward target: Self, amount: Double = 0.3) -> Self {
        let p = safe, q = target.safe, t = Self.bounded(amount, 0, 1)
        return Self(exposureEV: p.exposureEV + (q.exposureEV - p.exposureEV) * t,
                    blacks: p.blacks + (q.blacks - p.blacks) * t,
                    whites: p.whites + (q.whites - p.whites) * t,
                    shadows: p.shadows + (q.shadows - p.shadows) * t,
                    highlights: p.highlights + (q.highlights - p.highlights) * t)
    }
    var summary: String {
        let p = safe
        return String(format: "曝光 %+.2f EV · 暗部 +%.1f%% · 亮部 −%.1f%%", p.exposureEV, p.shadows * 100, p.highlights * 100)
    }

    static func linear(_ encoded: Double) -> Double {
        encoded <= 0.04045 ? encoded / 12.92 : pow((encoded + 0.055) / 1.055, 2.4)
    }
    static func encoded(_ linear: Double) -> Double {
        linear <= 0.0031308 ? linear * 12.92 : 1.055 * pow(linear, 1 / 2.4) - 0.055
    }

    /// Monotone, endpoint-preserving cubic curve in encoded neutral luminance.
    /// Black/white adjustments affect the toe/shoulder without percentile clipping.
    func tone(_ value: Double) -> Double {
        let p = safe
        let xs: [Double] = [0.0, 0.125, 0.25, 0.5, 0.75, 0.875, 1.0]
        let ys: [Double] = [0.0, 0.125 - p.blacks + p.shadows * 0.35,
                  0.25 - p.blacks * 0.4 + p.shadows, 0.5,
                  0.75 + p.whites * 0.4 - p.highlights,
                  0.875 + p.whites - p.highlights * 0.35, 1.0]
        let x = Self.bounded(value, 0, 1)
        var slopes = [Double](repeating: 0, count: xs.count)
        var secants = [Double]()
        for i in 0..<(xs.count - 1) {
            let difference = ys[i + 1] - ys[i]
            let interval = xs[i + 1] - xs[i]
            secants.append(difference / interval)
        }
        slopes[0] = secants[0]; slopes[xs.count - 1] = secants[secants.count - 1]
        for i in 1..<(xs.count - 1) {
            let h0 = xs[i] - xs[i - 1], h1 = xs[i + 1] - xs[i]
            let a = secants[i - 1], b = secants[i]
            if a > 0, b > 0 {
                slopes[i] = 3 * (h0 + h1) / ((2 * h1 + h0) / a + (h1 + 2 * h0) / b)
            }
        }
        var i = 0
        while i < xs.count - 2 && x > xs[i + 1] { i += 1 }
        let h = xs[i + 1] - xs[i], t = (x - xs[i]) / h
        let t2 = t * t, t3 = t2 * t
        let h00 = 2 * t3 - 3 * t2 + 1, h10 = t3 - 2 * t2 + t
        let h01 = -2 * t3 + 3 * t2, h11 = t3 - t2
        let y = h00 * ys[i] + h10 * h * slopes[i] + h01 * ys[i + 1] + h11 * h * slopes[i + 1]
        return Self.bounded(y, 0, 1)
    }

    /// Apply exposure in linear light and retain chromaticity through a neutral
    /// luminance curve. Compress out-of-gamut chroma towards grey instead of
    /// independently clipping channels; no saturation or WB boost is added.
    func rgb(_ r: Double, _ g: Double, _ b: Double) -> [Float] {
        let p = safe
        let input = [r, g, b].map { Self.linear(Self.bounded($0, 0, 1)) }
        let y = 0.2126 * input[0] + 0.7152 * input[1] + 0.0722 * input[2]
        guard y > 0.0000001 else { return [0, 0, 0, 1] }
        let gain = pow(2, p.exposureEV)
        // A positive exposure has a continuous, white-preserving shoulder.
        // At zero adjustment this is exactly the identity, even near white.
        let protected = y * gain / (1 + max(0, gain - 1) * y)
        let target = Self.linear(p.tone(Self.encoded(protected)))
        var channels = input.map { $0 * target / y }
        var chroma = 1.0
        for c in channels {
            if c > 1 { chroma = min(chroma, (1 - target) / (c - target)) }
            if c < 0 { chroma = min(chroma, target / (target - c)) }
        }
        channels = channels.map { target + ($0 - target) * max(0, chroma) }
        return channels.map { Float(Self.bounded(Self.encoded($0), 0, 1)) } + [1]
    }

    func cubeData(dimension: Int = 33) -> Data {
        let p = safe, gain = pow(2, p.exposureEV)
        let axis = (0..<dimension).map { Self.linear(Double($0) / Double(dimension - 1)) }
        let curve = (0...1024).map { p.tone(Double($0) / 1024) }
        var values = [Float]()
        values.reserveCapacity(dimension * dimension * dimension * 4)
        for b in 0..<dimension { for g in 0..<dimension { for r in 0..<dimension {
            let y = 0.2126 * axis[r] + 0.7152 * axis[g] + 0.0722 * axis[b]
            if y <= 0.0000001 { values.append(contentsOf: [0, 0, 0, 1]); continue }
            let exposed = y * gain / (1 + max(0, gain - 1) * y)
            let position = Self.bounded(Self.encoded(exposed), 0, 1) * 1024
            let i = min(1023, Int(position)), f = position - Double(i)
            let target = Self.linear(curve[i] + (curve[i + 1] - curve[i]) * f)
            let rr = axis[r] * target / y, gg = axis[g] * target / y, bb = axis[b] * target / y
            var chroma = 1.0
            for channel in [rr, gg, bb] where channel > 1 { chroma = min(chroma, (1 - target) / (channel - target)) }
            for channel in [rr, gg, bb] {
                values.append(Float(Self.bounded(Self.encoded(target + (channel - target) * max(0, chroma)), 0, 1)))
            }
            values.append(1)
        } } }
        return values.withUnsafeBytes { Data($0) }
    }
}

nonisolated struct AutoToneAnalysis: Sendable {
    let profile: AutoToneProfile
    let width: Int
    let height: Int
    let milliseconds: Double
}

nonisolated enum AutoToneEstimator {
    static func estimate(rgba: [UInt8], width: Int, height: Int) throws -> AutoToneProfile {
        guard width > 0, height > 0, width <= 320, height <= 320, rgba.count == width * height * 4 else {
            throw PhotoPipelineError.message("自动优化的小图数据无效")
        }
        let decode = (0...255).map { AutoToneProfile.linear(Double($0) / 255) }
        var histogram = [Int](repeating: 0, count: 256)
        for i in stride(from: 0, to: rgba.count, by: 4) {
            let y = 0.2126 * decode[Int(rgba[i])] + 0.7152 * decode[Int(rgba[i + 1])] + 0.0722 * decode[Int(rgba[i + 2])]
            let bin = min(255, max(0, Int((AutoToneProfile.encoded(y) * 255).rounded())))
            histogram[bin] += 1
        }
        func percentile(_ fraction: Double) -> Double {
            let goal = max(1, Int((Double(width * height) * fraction).rounded(.up)))
            var sum = 0
            for i in histogram.indices { sum += histogram[i]; if sum >= goal { return Double(i) / 255 } }
            return 1
        }
        let low = percentile(0.02), lower = percentile(0.1), mid = percentile(0.5)
        let upper = percentile(0.9), high = percentile(0.98), span = high - low
        // Uniform subjects and nearly blank frames contain insufficient evidence
        // for automatic exposure/contrast. Keep their intended tone intact.
        guard span > 0.08, high > 0.025, low < 0.975 else { return .identity }
        let highKey = mid > 0.7 && lower > 0.35
        let lowKey = mid < 0.16 && upper < 0.5
        var ev = log2(AutoToneProfile.linear(0.46) / max(0.002, AutoToneProfile.linear(mid))) * 0.42
        ev = AutoToneProfile.bounded(ev, highKey ? -0.12 : -0.45, lowKey ? 0.3 : 0.65)
        if abs(ev) < 0.04 { ev = 0 }
        let contrastEvidence = min(1, max(0, (span - 0.08) / 0.2))
        let blacks = highKey || lowKey ? 0 : min(0.025, low * 0.18) * contrastEvidence
        let whites = highKey || lowKey ? 0 : min(0.035, max(0, 0.97 - high) * 0.17) * contrastEvidence
        let backlit = high > 0.86 && mid < 0.43
        let shadows = lowKey ? 0 : (backlit ? min(0.045, (0.43 - mid) * 0.16) : 0)
        let highlights = high > 0.86 && ev > 0 ? min(0.055, ev * 0.07) : 0
        return AutoToneProfile(exposureEV: ev, blacks: blacks, whites: whites,
                               shadows: shadows, highlights: highlights).safe
    }
}

/// Cadence and adaptation state is pure value data; never persisted as a scene's
/// calibration. A new connection starts with no estimate. Failed attempts are
/// throttled too, and a captured recipe is independent of future updates.
nonisolated struct AutoToneTracker {
    private(set) var profile: AutoToneProfile?
    private var lastAttempt: TimeInterval?
    mutating func reset() { profile = nil; lastAttempt = nil }
    func shouldAnalyze(at time: TimeInterval) -> Bool {
        lastAttempt.map { time - $0 >= 0.75 } ?? true
    }
    mutating func beginAttempt(at time: TimeInterval) { lastAttempt = time }
    mutating func accept(_ estimate: AutoToneProfile) {
        profile = profile.map { $0.blended(toward: estimate) } ?? estimate.safe
    }
}
