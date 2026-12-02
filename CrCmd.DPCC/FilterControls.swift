import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct FilterControls: View {
    @ObservedObject var viewModel: CameraViewModel
    var showsPresetSelection = true
    @State private var isImporting = false
    @State private var importIsLUT = true
    @State private var showsPhoto = false
    @AppStorage("monitorShowParameters") private var showsParameters = true
    @AppStorage("monitorShowPhoneLevel") private var showsPhoneLevel = true
    @AppStorage("monitorRotationMode") private var rotationModeRaw = MonitorRotationMode.automatic.rawValue

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("滤镜与原图").font(.headline)
            AutoToneControls(viewModel: viewModel)
            PortraitControls(viewModel: viewModel)
            if showsPresetSelection { LiveFilterPicker(viewModel: viewModel, showsStrength: false, showsAutoTone: false, showsPortrait: false) }
            if let lut = viewModel.importedLUT, viewModel.filterSettings.preset == .custom {
                Text(lut.title).font(.caption).foregroundStyle(.secondary)
            }
            if viewModel.filterSettings.preset.bundledFilename != nil {
                Text(viewModel.filterSettings.preset.lookDescription).font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Text("强度").frame(width: 44, alignment: .leading)
                Slider(value: $viewModel.filterSettings.intensity, in: 0...1)
                    .accessibilityLabel("滤镜强度")
                Text(viewModel.filterSettings.intensity, format: .percent.precision(.fractionLength(0)))
                    .monospacedDigit().frame(width: 48, alignment: .trailing)
            }
            HStack {
                Text("曝光").frame(width: 44, alignment: .leading)
                Slider(value: $viewModel.filterSettings.exposure, in: -2...2, step: 0.05)
                    .accessibilityLabel("照片处理曝光")
                Text(String(format: "%+.1f", viewModel.filterSettings.exposure))
                    .monospacedDigit().frame(width: 48, alignment: .trailing)
            }
            HStack {
                Button { importIsLUT = true; isImporting = true } label: {
                    Label("导入 .cube", systemImage: "square.and.arrow.down")
                }
                Spacer()
                Button { importIsLUT = false; isImporting = true } label: {
                    Label("导入 JPEG", systemImage: "photo.badge.plus")
                }
                Spacer()
                Button("重置滤镜") { viewModel.filterSettings = FilterSettings() }
            }
            .font(.subheadline)
            .disabled(viewModel.isPhotoBusy)

            Toggle("拍照后自动接收原图并套用滤镜", isOn: $viewModel.automaticallyReceivePhotos)
                .disabled(viewModel.isPhotoBusy || viewModel.isWaitingForPhoto)
            Toggle("导出后同时保存到系统相册", isOn: $viewModel.automaticallySaveToPhotos)
            Toggle("拍摄后短暂回看实际成片", isOn: $viewModel.automaticallyReviewPhotos)
            Toggle("在取景画面显示拍摄参数", isOn: $showsParameters)
            Picker("监看屏幕方向", selection: $rotationModeRaw) {
                ForEach(MonitorRotationMode.allCases) { mode in Text(mode.title).tag(mode.rawValue) }
            }.pickerStyle(.segmented)
            Toggle("显示手机水平仪", isOn: $showsPhoneLevel)
            Text("水平仪测量手机的横倾与俯仰；手机与相机固定并对齐时，可用于辅助判断相机水平。")
                .font(.caption).foregroundStyle(.secondary)
            if viewModel.libraryPermissionDenied {
                Button("开启相册权限") { viewModel.openPhotoPermissionSettings() }
            }
            HStack(alignment: .top) {
                if viewModel.isPhotoBusy { ProgressView().controlSize(.small) }
                Text(viewModel.photoStatus).font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                Button("重新检查") { viewModel.preparePhotoReception() }
                    .font(.caption)
                    .disabled(viewModel.cameraStatus != "connected" || viewModel.isPhotoBusy)
            }
            if viewModel.isOriginalZVE10, viewModel.cameraStatus == "connected",
               viewModel.automaticallyReceivePhotos, !viewModel.photoReceptionReady {
                VStack(alignment: .leading, spacing: 6) {
                    Button("按相机现有设置校验试拍") { viewModel.useCurrentCameraSettingsForTrial() }
                        .buttonStyle(.bordered)
                        .disabled(viewModel.isPhotoBusy || viewModel.isWaitingForPhoto)
                    Text("已手动设为电脑+拍摄装置、原始、JPEG 时可使用。接收到的 JPEG 会按 ZV-E10 拍摄尺寸校验，2M 图不会被当作原图导出；SD 卡保存由相机当前设置决定。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            if viewModel.usesManualPhotoReception {
                Label("校验试拍已启用 · 收到后核对实际 JPEG 尺寸", systemImage: "checkmark.shield")
                    .font(.caption)
            }
            if !viewModel.photoReceptionDiagnostics.isEmpty {
                DisclosureGroup("原图接收诊断") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(viewModel.photoReceptionDiagnostics).font(.system(.caption2, design: .monospaced))
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        ShareLink(item: viewModel.photoReceptionDiagnostics) { Label("分享诊断文本", systemImage: "square.and.arrow.up") }
                            .font(.caption)
                    }.padding(.top, 8)
                }
            }
            if let error = viewModel.photoError {
                HStack(alignment: .top) {
                    Text(error).font(.caption).foregroundStyle(.red)
                    Spacer(minLength: 4)
                    Button { viewModel.photoError = nil } label: { Image(systemName: "xmark.circle") }
                }
            }
            if let photo = viewModel.latestPhoto {
                Button { showsPhoto = true } label: {
                    HStack {
                        if let image = viewModel.latestPhotoPreview {
                            Image(uiImage: image).resizable().scaledToFill().frame(width: 58, height: 44).clipped().clipShape(RoundedRectangle(cornerRadius: 6))
                        }
                        VStack(alignment: .leading) {
                            Text("查看最近导出的照片")
                            Text("\(photo.width) × \(photo.height) · \(photo.filterTitle)").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                    }
                }.buttonStyle(.plain)
            }
            Text("点击滤镜即可持续预览。拍摄时锁定效果，导出统一使用 sRGB JPEG；相机 SD 卡保留原文件。RAW+JPEG 请只传 JPEG。")
                .font(.caption).foregroundStyle(.secondary)
            DisclosureGroup("内置 LUT 与适用场景") {
                VStack(alignment: .leading, spacing: 10) {
                    Text("用于普通 JPEG／默认照片风格。建议关闭图片配置文件并固定白平衡；相机实时流与拍摄 JPEG 的颜色仍可能有差异。")
                    ForEach(FilterPreset.allCases.filter { $0.bundledFilename != nil }) { preset in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(preset.title).bold()
                            Text(preset.lookDescription).foregroundStyle(.secondary)
                        }
                    }
                    Text("富士风格为基于 Fuji Recipe Converter（MIT）的 8 款独立近似，按普通 JPEG 减轻部分反差与饱和度，不重复设置白平衡，不额外添加颗粒。首版未经 ZV-E10／富士配对实拍标定。")
                    Text("另外 8 款创意 LUT 来自 Lightframes（CC0-1.0）。适用于普通 JPEG；预览和成片使用相同 LUT。")
                    ForEach(BundledLUTSource.allCases, id: \.rawValue) { source in
                        Link("\(source.title) · \(source.license)", destination: URL(string: source.url)!)
                    }
                }.font(.caption).padding(.top, 8)
            }
        }
        .fileImporter(isPresented: $isImporting,
                      allowedContentTypes: importIsLUT ? [UTType(filenameExtension: "cube") ?? .data] : [.jpeg]) { result in
            switch result {
            case .success(let url): viewModel.importFile(url, isLUT: importIsLUT)
            case .failure(let error): viewModel.photoError = error.localizedDescription
            }
        }
        .sheet(isPresented: $showsPhoto) { PhotoReview(viewModel: viewModel) }
    }
}

private enum PhotoComparison: String, CaseIterable, Identifiable {
    case result = "最终成片", preview = "拍摄时预览", original = "原片"
    var id: String { rawValue }
}

struct PhotoReview: View {
    @ObservedObject var viewModel: CameraViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var share: PhotoShareItem?
    @State private var comparison = PhotoComparison.result
    @State private var comparisonImage: UIImage?

    private var comparisonURL: URL? {
        guard let photo = viewModel.latestPhoto else { return nil }
        switch comparison {
        case .result: return photo.filteredURL
        case .preview: return photo.referencePreviewURL
        case .original: return photo.originalURL
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    Picker("对照", selection: $comparison) {
                        ForEach(PhotoComparison.allCases.filter { $0 != .preview || viewModel.latestPhoto?.referencePreviewURL != nil }) {
                            Text($0.rawValue).tag($0)
                        }
                    }.pickerStyle(.segmented)
                    if let image = comparison == .result ? viewModel.latestPhotoPreview : comparisonImage {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 440)
                    } else { ProgressView().frame(height: 180) }
                    if comparison == .preview {
                        Text("这是拍摄时实际显示的滤镜画面，用于对照色调；预览分辨率低于原图。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if let photo = viewModel.latestPhoto {
                        Text("\(photo.width) × \(photo.height) · \(photo.filterTitle)").font(.headline)
                        if photo.portrait != nil {
                            Text(photo.portraitFaceCount == 0 ? "未识别到可靠人脸，美颜已跳过" : "人像美颜 · 已处理 \(photo.portraitFaceCount) 张人脸")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        if let auto = photo.autoTone {
                            Text("拍摄 / 处理时的自动参数：" + auto.summary).font(.caption).foregroundStyle(.secondary)
                        }
                        Label(viewModel.isLatestPhotoSaved ? "已自动保存到相册" : viewModel.isSavingLatestPhoto ? "正在保存到相册…" : "已保存在文件中",
                              systemImage: viewModel.isLatestPhotoSaved ? "checkmark.circle.fill" : "folder")
                            .font(.subheadline)
                        Button(viewModel.isLatestPhotoSaved ? "已保存到系统相册" : "保存滤镜图到系统相册") {
                            viewModel.saveLatestPhotoToLibrary()
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(viewModel.isLatestPhotoSaved || viewModel.isSavingLatestPhoto)
                        if viewModel.libraryPermissionDenied {
                            Button("开启相册权限") { viewModel.openPhotoPermissionSettings() }
                        }
                        HStack {
                            Button("分享滤镜图") { share = PhotoShareItem(url: photo.filteredURL) }
                            Spacer()
                            Button("分享原文件") { share = PhotoShareItem(url: photo.originalURL) }
                        }.buttonStyle(.bordered)
                        DisclosureGroup("重新处理原片") {
                            Button("按当前滤镜与自动设置另存一张") { viewModel.reprocessLatestPhoto() }
                                .disabled(viewModel.isPhotoBusy)
                                .padding(.top, 8)
                        }
                        Text(viewModel.photoStatus).font(.caption)
                        if let error = viewModel.photoError { Text(error).font(.caption).foregroundStyle(.red) }
                        Text("原片与成片也在“文件 → 我的 iPhone → ZV-E10 Monitor → ZVE10Photos”。相册未授权时仍会保留文件，之后可以重试保存。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.padding()
            }
            .navigationTitle("成片与预览对照").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
        .task(id: comparisonURL) {
            comparisonImage = nil
            guard comparison != .result, let url = comparisonURL else { return }
            let frame = await viewModel.imageProcessor.thumbnail(url)
            guard !Task.isCancelled else { return }
            comparisonImage = frame.map { UIImage(cgImage: $0.image) }
        }
        .onChange(of: viewModel.latestPhoto?.filteredURL) { _, _ in comparison = .result }
        .sheet(item: $share) { PhotoShareSheet(url: $0.url) }
    }
}

private struct PhotoShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

private struct PhotoShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
