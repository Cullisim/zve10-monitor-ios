import SwiftUI
import UIKit

struct LiveFilterPicker: View {
    @ObservedObject var viewModel: CameraViewModel
    var compact = false
    var showsStrength = true
    var showsAutoTone = true
    var showsPortrait = true
    @State private var category = FilterCategory.fuji

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showsAutoTone, !compact { AutoToneControls(viewModel: viewModel) }
            if showsPortrait, !compact { PortraitControls(viewModel: viewModel) }
            HStack(spacing: 10) {
                if showsAutoTone, compact { AutoToneControls(viewModel: viewModel, compact: true) }
                if showsPortrait, compact { PortraitControls(viewModel: viewModel, compact: true) }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(FilterCategory.allCases) { item in
                            Button { category = item } label: {
                                Text(item.rawValue).font(.caption)
                                    .foregroundStyle(category == item ? Color.yellow : Color.secondary)
                            }.buttonStyle(.plain)
                        }
                    }
                }
            }
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 9) {
                        ForEach(category.presets) { preset in
                            filterButton(preset).id(preset)
                        }
                    }.padding(.vertical, 3)
                }
                .onAppear { revealSelection(proxy) }
                .onChange(of: viewModel.filterSettings.preset) { _, _ in revealSelection(proxy) }
                .onChange(of: category) { _, _ in
                    if category.presets.contains(viewModel.filterSettings.preset) {
                        proxy.scrollTo(viewModel.filterSettings.preset, anchor: .center)
                    }
                }
            }
            if category == .fuji, !compact {
                Text("普通 JPEG 的富士风格近似").font(.caption2).foregroundStyle(.secondary)
            }
            if showsStrength {
                HStack(spacing: 10) {
                    Text("强度").font(.caption)
                    Slider(value: $viewModel.filterSettings.intensity, in: 0...1)
                        .frame(maxWidth: 240).accessibilityLabel("实时滤镜强度")
                    Text(viewModel.filterSettings.intensity, format: .percent.precision(.fractionLength(0)))
                        .font(.caption).monospacedDigit()
                    Spacer(minLength: 0)
                    if !viewModel.isPreviewCurrent, viewModel.previewImage != nil {
                        ProgressView().controlSize(.mini)
                        Text("切换中").font(.caption)
                    }
                }
            }
        }
    }

    private func revealSelection(_ proxy: ScrollViewProxy) {
        let preset = viewModel.filterSettings.preset
        if !category.presets.contains(preset) {
            category = FilterCategory.allCases.first { $0.presets.contains(preset) } ?? .builtIn
        }
        proxy.scrollTo(preset, anchor: .center)
    }

    private func filterButton(_ preset: FilterPreset) -> some View {
        let selected = viewModel.filterSettings.preset == preset
        return Button {
            viewModel.filterSettings.preset = preset
        } label: {
            VStack(spacing: 4) {
                ZStack {
                    Color.secondary.opacity(0.2)
                    if let image = viewModel.filterThumbnails[preset] {
                        Image(uiImage: image).resizable().scaledToFill()
                    } else { Image(systemName: "camera.filters").foregroundStyle(.secondary) }
                }
                .frame(width: compact ? 63 : 76, height: compact ? 42 : 52)
                .clipped().clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay { RoundedRectangle(cornerRadius: 8).stroke(selected ? Color.yellow : Color.clear, lineWidth: 2) }
                Text(preset.title).font(.caption2).lineLimit(1)
                    .foregroundStyle(selected ? Color.yellow : Color.primary)
            }
            .frame(width: compact ? 65 : 78)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(viewModel.isCapturingPhoto || !viewModel.isFilterAvailable(preset))
        .opacity(viewModel.isFilterAvailable(preset) ? 1 : 0.45)
        .accessibilityIdentifier("filter.\(preset.rawValue)")
        .accessibilityLabel("\(preset.title)实时滤镜")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct PortraitControls: View {
    @ObservedObject var viewModel: CameraViewModel
    var compact = false
    var body: some View {
        PortraitPanel(settings: $viewModel.portraitSettings, status: viewModel.portraitStatus, compact: compact,
                      isBusy: viewModel.isPhotoBusy || viewModel.isWaitingForPhoto)
    }
}

struct AutoToneControls: View {
    @ObservedObject var viewModel: CameraViewModel
    var compact = false
    var body: some View {
        AutoTonePanel(isEnabled: $viewModel.autoToneEnabled, strength: $viewModel.autoToneStrength,
                      summary: viewModel.autoToneSummary, status: viewModel.autoToneStatus, compact: compact,
                      isBusy: viewModel.isPhotoBusy || viewModel.isWaitingForPhoto)
    }
}

struct LatestPhotoButton: View {
    @ObservedObject var viewModel: CameraViewModel
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let image = viewModel.latestPhotoPreview {
                    Image(uiImage: image).resizable().scaledToFill()
                        .frame(width: 54, height: 42).clipped().clipShape(RoundedRectangle(cornerRadius: 6))
                }
                if let photo = viewModel.latestPhoto {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(photo.filterTitle) · \(photo.width)×\(photo.height)").font(.caption)
                        Label(viewModel.isLatestPhotoSaved ? "已存相册" : viewModel.isSavingLatestPhoto ? "正在存相册" : "已存文件",
                              systemImage: viewModel.isLatestPhotoSaved ? "checkmark.circle.fill" : "folder")
                            .font(.caption2)
                    }
                }
            }
        }.buttonStyle(.plain).accessibilityLabel("查看成片并对照拍摄时预览")
    }
}

/// Briefly show the actual exported image. Reopening a monitor does not replay
/// an older photo; switching a filter or taking another photo returns to live view.
struct PhotoReviewFlash: View {
    @ObservedObject var viewModel: CameraViewModel
    @State private var isVisible = false
    @State private var image: UIImage?
    @State private var title = ""
    @State private var hideTask: Task<Void, Never>?

    var body: some View {
        ZStack {
            if isVisible, let image {
                Color.black.opacity(0.92)
                Image(uiImage: image).resizable().scaledToFit().padding(10)
                VStack {
                    Text("成片回看 · \(title)").font(.caption.bold())
                        .padding(8).background(.black.opacity(0.7), in: Capsule())
                    Spacer()
                    Text("点按返回实时取景").font(.caption)
                        .padding(8).background(.black.opacity(0.7), in: Capsule())
                }.padding(12).foregroundStyle(.white)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle()).allowsHitTesting(isVisible)
        .onTapGesture { isVisible = false }
        .onChange(of: viewModel.latestPhoto?.filteredURL) { _, url in
            guard url != nil, viewModel.automaticallyReviewPhotos else { return }
            hideTask?.cancel()
            image = viewModel.latestPhotoPreview
            title = viewModel.latestPhoto?.filterTitle ?? ""
            isVisible = image != nil
            hideTask = Task {
                do { try await Task.sleep(for: .milliseconds(1400)) } catch { return }
                isVisible = false
            }
        }
        .onChange(of: viewModel.filterSettings) { _, _ in isVisible = false }
        .onChange(of: viewModel.autoToneEnabled) { _, _ in isVisible = false }
        .onChange(of: viewModel.portraitSettings) { _, _ in isVisible = false }
        .onChange(of: viewModel.autoToneStrength) { _, _ in isVisible = false }
        .onChange(of: viewModel.isCapturingPhoto) { _, capturing in if capturing { isVisible = false } }
        .onDisappear { hideTask?.cancel(); isVisible = false }
    }
}
