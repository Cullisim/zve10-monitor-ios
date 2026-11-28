import Foundation

/// Camera-reported settings only. App filter exposure is not camera exposure
/// compensation, and a stored Kelvin setting is not an Auto WB measurement.
nonisolated struct CameraTelemetry: Equatable, Sendable {
    let aperture: String?
    let shutter: String?
    let iso: String?
    let compensation: String?
    let whiteBalance: String?
    let mode: String?
    let battery: String?
    let updatedAt: Date?

    var hasValues: Bool { [aperture, shutter, iso, compensation, whiteBalance, mode, battery].contains { $0 != nil } }
    func isStale(at now: Date) -> Bool { updatedAt.map { now.timeIntervalSince($0) > 3 } ?? true }

    init(records: [SonyPropertyRecord] = [], updatedAt: Date = Date()) {
        let values = Dictionary(records.map { ($0.code, $0) }, uniquingKeysWith: { _, last in last })
        aperture = Self.aperture(values[0x5007]?.current)
        shutter = Self.shutter(values[0xD20D]?.current)
        iso = Self.iso(values[0xD21E]?.current)
        compensation = Self.compensation(values[0x5010] ?? values[0xD224])
        whiteBalance = Self.whiteBalance(values[0x5005]?.current, temperature: values[0xD20F]?.current)
        mode = Self.mode(values[0x500E]?.current)
        if let percent = values[0xD218]?.current, (0...100).contains(percent) { battery = "\(percent)%" }
        else { battery = nil }
        self.updatedAt = [aperture, shutter, iso, compensation, whiteBalance, mode, battery].contains { $0 != nil } ? updatedAt : nil
    }

    static func aperture(_ raw: Int64?) -> String? {
        guard let raw, raw > 0, raw < 0xFFFD else { return raw == 0xFFFD ? "关闭" : nil }
        let value = Double(raw) / 100
        let decimals = raw % 10 == 0 ? (value < 10 ? 1 : 0) : 2
        return "f/" + String(format: "%.*f", locale: Locale(identifier: "en_US_POSIX"), decimals, value)
    }

    static func shutter(_ raw: Int64?) -> String? {
        guard let raw, raw >= Int64(Int32.min), raw <= Int64(UInt32.max) else { return nil }
        let bits = UInt32(truncatingIfNeeded: raw)
        if bits == 0 { return "BULB" }
        if bits == UInt32.max { return nil }
        var n = Int(bits >> 16), d = Int(bits & 0xFFFF)
        guard n > 0, d > 0 else { return nil }
        var a = n, b = d
        while b != 0 { (a, b) = (b, a % b) }
        n /= a; d /= a
        if n == 1, d > 1 { return "1/\(d)" }
        if d == 1 { return "\(n)s" }
        if d <= 10 {
            return String(format: "%.1fs", locale: Locale(identifier: "en_US_POSIX"), Double(n) / Double(d))
        }
        return "\(n)/\(d)s"
    }

    static func iso(_ raw: Int64?) -> String? {
        guard let raw, raw >= 0, raw < Int64(UInt32.max) else { return nil }
        let value = raw & 0x00FF_FFFF
        if value == 0x00FF_FFFF { return "AUTO" }
        guard value > 0 else { return nil }
        return "\(value)"
    }

    static func compensation(_ record: SonyPropertyRecord?) -> String? {
        guard let record else { return nil }
        // Sony/standard PTP encode 1 EV as 1000. Accept signed INT16 or its
        // unsigned two's-complement representation without showing huge values.
        let raw = record.type == 4 ? Int64(Int16(bitPattern: UInt16(truncatingIfNeeded: record.current))) : record.current
        guard (-30000...30000).contains(raw) else { return nil }
        return String(format: "%+.1f", locale: Locale(identifier: "en_US_POSIX"), Double(raw) / 1000)
    }

    static func whiteBalance(_ raw: Int64?, temperature: Int64?) -> String? {
        guard let raw else { return nil }
        if raw == 0x8012 {
            guard let temperature, (1000...50000).contains(temperature) else { return "色温 —" }
            return "\(temperature)K"
        }
        return [1: "手动", 2: "自动", 3: "单次自动", 4: "日光", 5: "荧光灯", 6: "白炽灯", 7: "闪光灯",
                0x8001: "暖白荧光", 0x8002: "冷白荧光", 0x8003: "日白荧光", 0x8004: "日光荧光",
                0x8010: "阴天", 0x8011: "阴影", 0x8020: "自定1", 0x8021: "自定2", 0x8022: "自定3", 0x8023: "自定"][Int(raw)]
    }

    static func mode(_ raw: Int64?) -> String? {
        guard let raw, raw >= 0 else { return nil }
        switch raw & 0xFFFF {
        case 1: return "M"
        case 2: return "P"
        case 3: return "A"
        case 4: return "S"
        case 0x8000, 0x8001: return "AUTO"
        case 0x8050: return "视频 P"
        case 0x8051: return "视频 A"
        case 0x8052: return "视频 S"
        case 0x8053: return "视频 M"
        default: return nil
        }
    }
}
