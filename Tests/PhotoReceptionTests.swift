import Foundation

@MainActor private final class MockSonyPhotoTransport: SonyPhotoSetupTransport {
    var photoProtocolVersion: UInt16 = 300
    var values: [UInt16: Int64] = [0xD222: 1, 0xD268: 2, 0xD269: 1]
    var writes: [UInt16] = []
    var rejectedCode: UInt16?
    var legacyGetSet = false
    var settleReads = 0
    private var pending: (UInt16, Int64, Int)?

    func readPhotoSetupProperties() async throws -> [SonyPropertyRecord] {
        if let (code, value, remaining) = pending {
            if remaining == 0 { values[code] = value; pending = nil }
            else { pending = (code, value, remaining - 1) }
        }
        return values.keys.sorted().map { code in
            let enabled: UInt8 = code == 0xD222 || values[0xD222] == 17 ? 1 : 0
            return SonyPropertyRecord(code: code, type: code == 0xD222 ? 4 : 2,
                                      getSet: legacyGetSet ? 0 : 1, enabled: enabled,
                                      current: values[code]!, form: 2,
                                      choices: code == 0xD222 ? [1, 16, 17] : code == 0xD268 ? [1, 2] : [1, 2, 3])
        }
    }
    func writePhotoSetupProperty(_ property: SonyPropertyRecord, value: Int64) async throws {
        if property.code == rejectedCode { throw PhotoPipelineError.message("PTP 0x2019") }
        if property.code != 0xD222, values[0xD222] != 17 { throw PhotoPipelineError.message("Dependent setting is disabled") }
        writes.append(property.code)
        pending = (property.code, value, settleReads)
    }
}

extension PhotoPipelineTests {
    @MainActor static func testPhotoReception() async throws {
        var info = Data()
        append(200, bytes: 2, to: &info)
        append(2, bytes: 4, to: &info)
        for value: UInt64 in [0xD222, 0xD268] { append(value, bytes: 2, to: &info) }
        append(3, bytes: 4, to: &info)
        for value: UInt64 in [0xD2C1, 0xD2C2, 0xD2C8] { append(value, bytes: 2, to: &info) }
        let decoded = try SonyRemoteDeviceInfo(data: info)
        try check(decoded.version == 200 && decoded.controls == [0xD2C1, 0xD2C2, 0xD2C8], "negotiated version and complete two-byte control codes")
        try reject("truncated capability array") { _ = try SonyRemoteDeviceInfo(data: info.dropLast()) }

        var single = Data(repeating: 0, count: 8)
        let fixtures: [(UInt64, UInt64, [UInt64])] = [(0xD222, 4, [1, 16, 17]), (0xD268, 2, [1, 2])]
        for (code, type, values) in fixtures {
            append(code, bytes: 2, to: &single); append(type, bytes: 2, to: &single)
            single.append(contentsOf: [0, 1])
            let width = type == 4 ? 2 : 1
            append(1, bytes: width, to: &single); append(1, bytes: width, to: &single)
            single.append(2); append(UInt64(values.count), bytes: 2, to: &single)
            for value in values { append(value, bytes: width, to: &single) }
        }
        let legacy = try SonyPropertyRecord.decode(single)
        try check(legacy.count == 2 && legacy[0].choices == [1, 16, 17] && legacy[1].choices == [1, 2],
                  "single enum list does not consume the next property as a second list")
        try check(legacy[0].isWritable(protocolVersion: 200) && !legacy[0].isWritable(protocolVersion: 300),
                  "GetSet=0 enabled legacy property is writable only in negotiated legacy mode")
        try reject("truncated single enum") { _ = try SonyPropertyRecord.decode(single.dropLast()) }

        let noEvents = MockSonyPhotoTransport()
        noEvents.settleReads = 2
        let ready = try await SonyPhotoSetup.prepare(noEvents, pause: {})
        try check(ready.sizeConfirmed && noEvents.writes == [0xD222, 0xD268, 0xD269],
                  "destination is set first, dependent properties are refreshed, and readback succeeds without camera events")

        let alreadyCorrect = MockSonyPhotoTransport()
        alreadyCorrect.values = [0xD222: 17, 0xD268: 1, 0xD269: 0]
        let existing = try await SonyPhotoSetup.prepare(alreadyCorrect, pause: {})
        try check(existing.sizeConfirmed && alreadyCorrect.writes.isEmpty, "already correct settings and disabled JPEG-only RAW+J do not get rewritten")

        let jpegOnly = MockSonyPhotoTransport()
        jpegOnly.values = [0xD222: 17, 0xD268: 1, 0xD269: 1, 0xD253: 3]
        let jpegReport = try await SonyPhotoSetup.prepare(jpegOnly, pause: {})
        try check(jpegReport.sizeConfirmed && jpegOnly.writes.isEmpty, "JPEG file format does not require rewriting an irrelevant RAW+J parameter")

        let oldBody = MockSonyPhotoTransport()
        oldBody.photoProtocolVersion = 200; oldBody.legacyGetSet = true
        let oldReport = try await SonyPhotoSetup.prepare(oldBody, pause: {})
        try check(oldReport.sizeConfirmed, "legacy enabled flags work through the actual setup coordinator")

        let missingSize = MockSonyPhotoTransport()
        missingSize.values = [0xD222: 17, 0xD269: 0]
        let uncertain = try await SonyPhotoSetup.prepare(missingSize, pause: {})
        try check(!uncertain.sizeConfirmed && uncertain.diagnostics.contains("D268"), "missing size stays explicitly unconfirmed")

        let rejected = MockSonyPhotoTransport()
        rejected.rejectedCode = 0xD268
        var reportedFailure = false
        do { _ = try await SonyPhotoSetup.prepare(rejected, pause: {}) }
        catch { reportedFailure = error.localizedDescription.contains("D268") && error.localizedDescription.contains("2019") }
        try check(reportedFailure, "failed writes report the property and camera response instead of a generic settings message")

        let noReadback = MockSonyPhotoTransport()
        noReadback.settleReads = 20
        var rejectedStaleRead = false
        do { _ = try await SonyPhotoSetup.prepare(noReadback, pause: {}) }
        catch { rejectedStaleRead = error.localizedDescription.contains("D222") && error.localizedDescription.contains("实际1") }
        try check(rejectedStaleRead, "an accepted write is not considered successful until the requested value is actually read back")

        let all = PhotoResolutionRequirement.zve10()
        try check(all.accepts(width: 2000, height: 2000) && all.accepts(width: 6000, height: 4000), "actual ZV-E10 S and L JPEG sizes remain supported")
        for (w, h) in [(1920, 1080), (1616, 1080), (1600, 1200), (2000, 1000)] {
            try check(!all.accepts(width: w, height: h), "2M transfer cannot be accepted as original JPEG")
        }
        let large = PhotoResolutionRequirement.zve10(imageSize: 1, aspect: 1)
        try check(large.accepts(width: 4000, height: 6000) && !large.accepts(width: 4240, height: 2832),
                  "capture uses independently known JPEG size and accepts EXIF orientation swaps")
        print("PASS: Sony legacy/single-list parsing, destination-first setup, delayed readback without events, disabled RAW+J, explicit failures and ZV-E10 size gate")
    }
}
