import SwiftUI

struct CameraParameterOverlay: View {
    let telemetry: CameraTelemetry
    let filterTitle: String
    let intensity: Double
    var isBusy = false
    var isPreviewCurrent = true
    var compact = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { context in
            CameraParameterPanel(telemetry: telemetry, filterTitle: filterTitle, intensity: intensity,
                                 status: !telemetry.hasValues ? "等待读取参数" : isBusy ? "传图 / 处理中 · 参数暂停" :
                                    telemetry.isStale(at: context.date) ? "参数暂未更新" : nil,
                                 isPreviewCurrent: isPreviewCurrent, compact: compact)
        }
        .allowsHitTesting(false)
    }
}

/// A separate SwiftUI overlay: these labels never enter the JPEG/filter graph.
struct CameraParameterPanel: View {
    let telemetry: CameraTelemetry
    let filterTitle: String
    let intensity: Double
    var status: String? = nil
    var isPreviewCurrent = true
    var compact = false

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 7) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 18) { exposureFields; colorFields }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 7) {
                    HStack(spacing: 16) { exposureFields }
                    HStack(spacing: 16) { colorFields }
                }.fixedSize(horizontal: true, vertical: false)
            }
            HStack(spacing: 7) {
                Text("滤镜").foregroundStyle(.white.opacity(0.65))
                Text(filterTitle).lineLimit(1).truncationMode(.middle)
                Text(intensity, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                if !isPreviewCurrent { Text("切换中").foregroundStyle(.yellow) }
                if let status { Text(status).foregroundStyle(.white.opacity(0.65)).lineLimit(1) }
            }
            .font(.caption2)
            .accessibilityElement(children: .combine)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 11).padding(.vertical, compact ? 6 : 8)
        .background(.black.opacity(0.63), in: RoundedRectangle(cornerRadius: 10))
        .accessibilityIdentifier("camera.parameters")
    }

    @ViewBuilder private var exposureFields: some View {
        value("模式", telemetry.mode)
        value("光圈", telemetry.aperture)
        value("快门", telemetry.shutter)
        value("ISO", telemetry.iso)
    }
    @ViewBuilder private var colorFields: some View {
        value("相机 EV", telemetry.compensation)
        value("白平衡", telemetry.whiteBalance)
        if let battery = telemetry.battery { value("相机电量", battery) }
    }
    private func value(_ title: String, _ text: String?) -> some View {
        Group {
            if compact {
                HStack(spacing: 4) {
                    Text(title).font(.caption2).foregroundStyle(.white.opacity(0.65))
                    Text(text ?? "—").font(.caption.weight(.semibold)).monospacedDigit()
                }
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.caption2).foregroundStyle(.white.opacity(0.65))
                    Text(text ?? "—").font(.caption.weight(.semibold)).monospacedDigit()
                }
            }
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title)：\(text ?? "未上报")")
    }
}
