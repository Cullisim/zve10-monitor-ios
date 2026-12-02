import SwiftUI

struct PortraitPanel: View {
    @Binding var settings: PortraitSettings
    let status: String
    var compact = false
    var isBusy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button { settings.isEnabled.toggle() } label: {
                    Label(compact ? "人像" : "人像美颜", systemImage: "person.crop.circle")
                        .font(compact ? .caption.bold() : .subheadline.bold())
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(settings.isEnabled ? Color.pink.opacity(0.2) : Color.secondary.opacity(0.15), in: Capsule())
                        .foregroundStyle(settings.isEnabled ? Color.pink : Color.primary)
                        .overlay { Capsule().stroke(settings.isEnabled ? Color.pink : Color.clear, lineWidth: 1) }
                }.buttonStyle(.plain).disabled(isBusy)
                    .accessibilityLabel(settings.isEnabled ? "关闭人像美颜" : "开启人像美颜")
                    .accessibilityIdentifier("monitor.portrait")
                if !compact {
                    Text(settings.isEnabled ? "局部肤色与轻磨皮" : "默认关闭").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    Button("恢复自然") { settings = PortraitSettings(isEnabled: settings.isEnabled) }
                        .font(.caption).disabled(isBusy)
                }
            }
            if !compact {
                if settings.isEnabled {
                    slider("轻磨皮", value: $settings.smoothing)
                    slider("肤色提亮", value: $settings.brightness)
                    slider("红润", value: $settings.rosiness)
                    HStack {
                        Text("肤色冷暖").font(.caption).frame(width: 64, alignment: .leading)
                        Slider(value: $settings.warmth, in: -1...1).accessibilityLabel("肤色冷暖")
                        Text(settings.warmth < -0.03 ? "偏冷" : settings.warmth > 0.03 ? "偏暖" : "中性")
                            .font(.caption).frame(width: 40, alignment: .trailing)
                    }.disabled(isBusy)
                }
                Text(isBusy ? "拍摄设置已锁定" : status).font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("首版主要处理面部；保留原图，建议低强度对照肤质与脸颈颜色。")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
    private func slider(_ title: String, value: Binding<Double>) -> some View {
        HStack {
            Text(title).font(.caption).frame(width: 64, alignment: .leading)
            Slider(value: value, in: 0...1).accessibilityLabel(title)
            Text(value.wrappedValue, format: .percent.precision(.fractionLength(0)))
                .font(.caption.monospacedDigit()).frame(width: 40, alignment: .trailing)
        }.disabled(isBusy)
    }
}
