import Foundation

extension PhotoPipelineTests {
    static func testCameraTelemetry() throws {
        func property(_ code: UInt16, _ current: Int64, type: UInt16 = 4) -> SonyPropertyRecord {
            SonyPropertyRecord(code: code, type: type, getSet: 0, enabled: 2, current: current, form: 0, choices: [])
        }
        let now = Date(timeIntervalSince1970: 1000)
        let snapshot = CameraTelemetry(records: [
            property(0x5007, 280), property(0xD20D, 0x0001007D, type: 6),
            property(0xD21E, 0x00FFFFFF, type: 6), property(0x5010, -700, type: 3),
            property(0x5005, 0x8012), property(0xD20F, 5600, type: 6),
            property(0x500E, 1), property(0xD218, 72, type: 2),
        ], updatedAt: now)
        try check(snapshot.aperture == "f/2.8" && snapshot.shutter == "1/125", "camera aperture hundredths and packed rational shutter")
        try check(snapshot.iso == "AUTO" && snapshot.compensation == "-0.7", "auto ISO sentinel and signed thousandth-EV units")
        try check(snapshot.whiteBalance == "5600K" && snapshot.mode == "M" && snapshot.battery == "72%", "camera WB, exposure mode and battery")
        try check(!snapshot.isStale(at: now.addingTimeInterval(2)) && snapshot.isStale(at: now.addingTimeInterval(4)),
                  "paused parameter reads become visibly stale rather than claiming to be live")

        try check(CameraTelemetry.aperture(400) == "f/4.0" && CameraTelemetry.aperture(1100) == "f/11", "aperture display precision")
        try check(CameraTelemetry.aperture(0xFFFD) == "关闭" && CameraTelemetry.aperture(0xFFFE) == nil && CameraTelemetry.aperture(0xFFFF) == nil,
                  "lens closed and missing-value sentinels")
        try check(CameraTelemetry.shutter(0) == "BULB" && CameraTelemetry.shutter(0x012C000A) == "30s", "bulb and 300/10 long exposure")
        try check(CameraTelemetry.shutter(0x000A04E2) == "1/125" && CameraTelemetry.shutter(0x0003000A) == "0.3s", "equivalent rational and decimal shutter speeds")
        try check(CameraTelemetry.shutter(0xFFFFFFFF) == nil && CameraTelemetry.shutter(-1) == nil && CameraTelemetry.shutter(0x00010000) == nil,
                  "unknown shutter and zero denominator do not produce bogus values")
        try check(CameraTelemetry.iso(0x10000064) == "100" && CameraTelemetry.iso(0x01001900) == "6400", "Sony ISO mode/extension bits are not treated as sensitivity")
        try check(CameraTelemetry.iso(0) == nil && CameraTelemetry.iso(0xFFFFFFFF) == nil, "missing ISO is not reported as zero or an enormous value")
        try check(CameraTelemetry.compensation(property(0x5010, 64836)) == "-0.7", "unsigned 16-bit compensation is decoded as signed")
        try check(CameraTelemetry.compensation(property(0x5010, 333, type: 3)) == "+0.3", "positive one-third EV rounds for display")
        try check(CameraTelemetry.compensation(property(0x5010, 0x7FFF, type: 3)) == nil, "unknown EV sentinel is hidden")
        try check(CameraTelemetry.whiteBalance(2, temperature: 5600) == "自动", "Auto WB never displays a stale manual Kelvin setting")
        try check(CameraTelemetry.whiteBalance(0x8010, temperature: 5600) == "阴天", "preset WB is not replaced by saved Kelvin")
        try check(CameraTelemetry.whiteBalance(0x8012, temperature: nil) == "色温 —" && CameraTelemetry.whiteBalance(0x8021, temperature: 5600) == "自定2",
                  "missing temperature and custom preset are labelled honestly")
        try check(CameraTelemetry.mode(0x00020003) == "A" && CameraTelemetry.mode(0x00078053) == "视频 M", "16- and 32-bit Sony exposure mode variants")
        let empty = CameraTelemetry()
        try check(!empty.hasValues && empty.updatedAt == nil && empty.isStale(at: now), "disconnect reset contains no stale camera values")
        let partial = CameraTelemetry(records: [property(0xD224, 1000, type: 3), property(0xD218, 0xFF, type: 2)], updatedAt: now)
        try check(partial.compensation == "+1.0" && partial.aperture == nil && partial.battery == nil, "available fallback EV is kept while absent/invalid fields remain missing")
        print("PASS: live camera parameter units, rational shutter, ISO flags, signed EV, truthful WB/missing values and stale-state handling")
    }
}
