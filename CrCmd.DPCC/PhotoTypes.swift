import Foundation
import CoreGraphics

nonisolated enum FilterPreset: String, CaseIterable, Identifiable, Codable, Sendable {
    case original, warm, clear, film, cinema, mono, custom
    case coastal, golden, ink, sage, rose, midnight, ember, silver
    case fujiChrome, fujiNegative, fujiNostalgic, fujiAstia, fujiProNeg, fujiVelvia, fujiEterna, fujiAcros
    var id: String { rawValue }
    var title: String {
        switch self {
        case .original: "原色"
        case .warm: "暖阳"
        case .clear: "清透"
        case .film: "复古"
        case .cinema: "电影"
        case .mono: "黑白"
        case .custom: "自定义 LUT"
        case .coastal: "海岸清透"
        case .golden: "日落暖阳"
        case .ink: "墨影黑白"
        case .sage: "森系柔绿"
        case .rose: "玫瑰胶片"
        case .midnight: "都市夜景"
        case .ember: "暖肤人像"
        case .silver: "银雨冷调"
        case .fujiChrome: "经典正片"
        case .fujiNegative: "经典负片"
        case .fujiNostalgic: "怀旧负片"
        case .fujiAstia: "柔和人像"
        case .fujiProNeg: "标准负片"
        case .fujiVelvia: "鲜艳风景"
        case .fujiEterna: "电影柔调"
        case .fujiAcros: "质感黑白"
        }
    }

    var bundledFilename: String? {
        switch self {
        case .coastal: "coastal-mist.cube"
        case .golden: "golden-hour-glow.cube"
        case .ink: "ink-stone.cube"
        case .sage: "sage-garden.cube"
        case .rose: "rose-fade.cube"
        case .midnight: "midnight-city.cube"
        case .ember: "ember-portrait.cube"
        case .silver: "silver-rain.cube"
        case .fujiChrome: "fuji-classic-chrome-jpeg.cube"
        case .fujiNegative: "fuji-classic-neg-jpeg.cube"
        case .fujiNostalgic: "fuji-nostalgic-neg-jpeg.cube"
        case .fujiAstia: "fuji-astia-jpeg.cube"
        case .fujiProNeg: "fuji-pro-neg-std-jpeg.cube"
        case .fujiVelvia: "fuji-velvia-jpeg.cube"
        case .fujiEterna: "fuji-eterna-jpeg.cube"
        case .fujiAcros: "fuji-acros-jpeg.cube"
        default: nil
        }
    }

    var usesLUT: Bool { self == .custom || bundledFilename != nil }
    var isFujiApproximation: Bool {
        switch self {
        case .fujiChrome, .fujiNegative, .fujiNostalgic, .fujiAstia, .fujiProNeg, .fujiVelvia, .fujiEterna, .fujiAcros: true
        default: false
        }
    }
    var bundledSource: BundledLUTSource? {
        guard bundledFilename != nil else { return nil }
        return isFujiApproximation ? .fujiRecipeConverter : .lightframes
    }

    var lookDescription: String {
        switch self {
        case .coastal: "偏冷、柔和蓝调，适合海边与晴天风景"
        case .golden: "琥珀暖调，适合日落与逆光人像"
        case .ink: "高反差黑白，适合街拍与建筑"
        case .sage: "低饱和柔绿，适合树林与自然光"
        case .rose: "柔粉暗部与褪色质感，适合胶片人像"
        case .midnight: "青色暗部、暖色灯光，适合城市夜景"
        case .ember: "暖肤色与浓郁红色，适合人像"
        case .silver: "冷调、低饱和，适合阴雨与雪景"
        case .fujiChrome: "Classic Chrome 风格近似；低饱和、深蓝调，适合纪实与街拍"
        case .fujiNegative: "Classic Neg. 风格近似；较深暗部与冷绿，适合街头和日常"
        case .fujiNostalgic: "Nostalgic Neg. 风格近似；暖金高光，适合怀旧人像"
        case .fujiAstia: "ASTIA 风格近似；柔和反差与肤色，适合自然光人像"
        case .fujiProNeg: "PRO Neg. Std 风格近似；柔反差、低饱和，适合人像"
        case .fujiVelvia: "Velvia 风格近似；鲜艳蓝绿与较强反差，适合风景"
        case .fujiEterna: "ETERNA 风格近似；柔和高光与低饱和，适合电影感"
        case .fujiAcros: "ACROS 风格近似；有层次的黑白反差，不额外添加颗粒"
        default: title
        }
    }
}

nonisolated enum FilterCategory: String, CaseIterable, Identifiable {
    case fuji = "富士风格"
    case builtIn = "内置 LUT", portrait = "人像", landscape = "风景", filmNight = "胶片 / 夜景", basic = "基础 / 导入"
    var id: String { rawValue }
    var presets: [FilterPreset] {
        switch self {
        case .fuji: [.original, .fujiChrome, .fujiNegative, .fujiNostalgic, .fujiAstia, .fujiProNeg, .fujiVelvia, .fujiEterna, .fujiAcros]
        case .builtIn: [.original, .ember, .golden, .rose, .coastal, .sage, .midnight, .silver, .ink]
        case .portrait: [.original, .fujiAstia, .fujiProNeg, .fujiNostalgic, .ember, .golden, .rose]
        case .landscape: [.original, .fujiVelvia, .fujiChrome, .coastal, .sage, .silver, .golden]
        case .filmNight: [.original, .fujiChrome, .fujiNegative, .fujiEterna, .fujiAcros, .rose, .midnight, .ink, .film, .cinema]
        case .basic: [.original, .warm, .clear, .film, .cinema, .mono, .custom]
        }
    }
}

nonisolated struct FilterSettings: Codable, Equatable, Sendable {
    var preset: FilterPreset = .original
    var intensity: Double = 1
    var exposure: Double = 0
}

/// A value snapshot: changing the UI or importing another LUT cannot change
/// a photo that is already waiting to be received or processed.
nonisolated struct FilterRecipe: Sendable {
    let settings: FilterSettings
    let lut: CubeLUT?
    let autoTone: AutoToneProfile?
    let portrait: PortraitSettings?

    init(settings: FilterSettings, lut: CubeLUT?, autoTone: AutoToneProfile? = nil, portrait: PortraitSettings? = nil) {
        self.settings = settings
        self.lut = lut
        self.autoTone = autoTone
        self.portrait = portrait
    }
}

nonisolated struct CaptureLook: Sendable {
    let id = UUID()
    let recipe: FilterRecipe
    var referenceFrame: PreviewFrame? = nil
    var capturedAt: Date? = nil
    var resolutionRequirement: PhotoResolutionRequirement? = nil
}

nonisolated struct PhotoSaveTracker: Sendable {
    private(set) var savedIdentifiers: [String]
    private var inFlight: Set<String> = []

    init(savedIdentifiers: [String] = []) { self.savedIdentifiers = Array(savedIdentifiers.suffix(512)) }
    static func identifier(for url: URL) -> String {
        url.deletingLastPathComponent().lastPathComponent + "/" + url.lastPathComponent
    }
    func isSaved(_ id: String) -> Bool { savedIdentifiers.contains(id) }
    func isSaving(_ id: String) -> Bool { inFlight.contains(id) }
    mutating func begin(_ id: String) -> Bool {
        guard !isSaved(id), !isSaving(id) else { return false }
        inFlight.insert(id)
        return true
    }
    mutating func finish(_ id: String, succeeded: Bool) {
        guard inFlight.remove(id) != nil else { return }
        if succeeded, !isSaved(id) {
            savedIdentifiers.append(id)
            savedIdentifiers = Array(savedIdentifiers.suffix(512))
        }
    }
}

nonisolated struct PhotoObjectInfo: Sendable {
    let format: UInt16
    let byteCount: Int
    let width: Int
    let height: Int
    let filename: String

    init(data: Data) throws {
        var reader = PhotoByteReader(data)
        try reader.skip(4)
        format = try reader.u16()
        try reader.skip(2)
        byteCount = Int(try reader.u32())
        try reader.skip(14)
        width = Int(try reader.u32())
        height = Int(try reader.u32())
        try reader.skip(18)
        filename = try reader.ptpString()
        guard byteCount > 0, byteCount <= 128 * 1024 * 1024 else {
            throw PhotoPipelineError.message("照片大小无效或超过 128 MB，已停止接收")
        }
    }
}

nonisolated enum PhotoPipelineError: LocalizedError {
    case message(String)
    var errorDescription: String? {
        switch self { case .message(let text): text }
    }
}

/// Bounded readers are shared by the object-info and Sony property decoders.
nonisolated struct PhotoByteReader {
    let data: Data
    var offset = 0
    init(_ data: Data) { self.data = data }
    var remaining: Int { data.count - offset }
    mutating func skip(_ count: Int) throws {
        guard count >= 0, count <= remaining else { throw PhotoPipelineError.message("相机返回的数据不完整") }
        offset += count
    }
    mutating func unsigned(_ bytes: Int) throws -> UInt64 {
        guard bytes > 0, bytes <= 8, bytes <= remaining else { throw PhotoPipelineError.message("相机返回的数据不完整") }
        var result: UInt64 = 0
        for index in 0..<bytes { result |= UInt64(data[offset + index]) << (index * 8) }
        offset += bytes
        return result
    }
    mutating func u8() throws -> UInt8 { UInt8(try unsigned(1)) }
    mutating func u16() throws -> UInt16 { UInt16(try unsigned(2)) }
    mutating func u32() throws -> UInt32 { UInt32(try unsigned(4)) }
    func peekU16() throws -> UInt16 {
        var copy = self
        return try copy.u16()
    }
    mutating func ptpString() throws -> String {
        let length = Int(try u8())
        guard length * 2 <= remaining else { throw PhotoPipelineError.message("照片文件名数据不完整") }
        var units: [UInt16] = []
        for _ in 0..<length { units.append(try u16()) }
        if units.last == 0 { units.removeLast() }
        return String(decoding: units, as: UTF16.self)
    }
    mutating func scalar(_ type: UInt16) throws -> Int64 {
        if type == 0xFFFF { _ = try ptpString(); return 0 }
        if type & 0x4000 != 0 {
            let count = Int(try u32())
            let base = type & 0x3FFF
            let size = try scalarSize(base)
            guard count <= remaining / size else { throw PhotoPipelineError.message("相机属性数组不完整") }
            try skip(count * size)
            return 0
        }
        let size = try scalarSize(type)
        if size == 16 { try skip(size); return 0 }
        let value = try unsigned(size)
        if type % 2 == 1, size < 8 {
            let shift = 64 - size * 8
            return Int64(bitPattern: value << shift) >> shift
        }
        return Int64(bitPattern: value)
    }
    private func scalarSize(_ type: UInt16) throws -> Int {
        guard (1...10).contains(type) else { throw PhotoPipelineError.message("不支持的相机属性类型") }
        return 1 << Int((type - 1) / 2)
    }
}

nonisolated struct SonyPropertyRecord: Sendable {
    let code: UInt16
    let type: UInt16
    let getSet: UInt8
    let enabled: UInt8
    let current: Int64
    let form: UInt8
    let choices: [Int64]

    func isWritable(protocolVersion: UInt16) -> Bool {
        // Older Sony bodies can report GetSet=0 for enabled, writable properties.
        enabled == 1 && (protocolVersion < 300 || getSet == 1)
    }

    func allows(_ value: Int64) -> Bool {
        if form == 1, choices.count == 3 {
            let step = choices[2]
            return value >= choices[0] && value <= choices[1] && step > 0 && (value - choices[0]) % step == 0
        }
        return form != 2 || choices.isEmpty || choices.contains(value)
    }

    static func decode(_ data: Data) throws -> [SonyPropertyRecord] {
        var reader = PhotoByteReader(data)
        try reader.skip(8)
        var records: [SonyPropertyRecord] = []
        while reader.remaining > 0 {
            guard records.count < 4096 else { throw PhotoPipelineError.message("相机属性数量异常") }
            let code = try reader.u16(), type = try reader.u16()
            let getSet = try reader.u8(), enabled = try reader.u8()
            _ = try reader.scalar(type)
            let current = try reader.scalar(type)
            let form = try reader.u8()
            var choices: [Int64] = []
            switch form {
            case 0: break
            case 1:
                for _ in 0..<3 { choices.append(try reader.scalar(type)) }
            case 2:
                // Earlier bodies have one enum list; newer responses may append
                // a second, currently-settable list. A following property code
                // is >= 0x5000, not a small secondary-list count (libgphoto2).
                let supportedCount = Int(try reader.u16())
                guard supportedCount <= reader.remaining else { throw PhotoPipelineError.message("相机属性列表不完整") }
                for _ in 0..<supportedCount { choices.append(try reader.scalar(type)) }
                if reader.remaining >= 2, try reader.peekU16() < 0x200 {
                    let settableCount = Int(try reader.u16())
                    guard settableCount <= reader.remaining else { throw PhotoPipelineError.message("相机属性列表不完整") }
                    choices.removeAll(keepingCapacity: true)
                    for _ in 0..<settableCount { choices.append(try reader.scalar(type)) }
                }
            default: throw PhotoPipelineError.message("相机属性格式无法识别")
            }
            records.append(Self(code: code, type: type, getSet: getSet, enabled: enabled,
                                current: current, form: form, choices: choices))
        }
        return records
    }
}

nonisolated struct PreviewFrame: @unchecked Sendable {
    // CGImages rendered by CIContext are immutable and safe to pass to the UI.
    let image: CGImage
    var portraitFaceCount: Int? = nil
}

nonisolated struct ProcessedPhoto: Sendable {
    let originalURL: URL
    let filteredURL: URL
    let width: Int
    let height: Int
    let filterTitle: String
    let referencePreviewURL: URL?
    let settings: FilterSettings
    let autoTone: AutoToneProfile?
    var portrait: PortraitSettings? = nil
    var portraitFaceCount: Int = 0
}
