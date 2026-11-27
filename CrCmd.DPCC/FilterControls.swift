import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct FilterControls: View {
    @ObservedObject var viewModel: CameraViewModel
    @State private var isImporting = false
    @State private var importIsLUT = true
    @State private var showsPhoto = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("滤镜与原图").font(.headline)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(FilterPreset.allCases) { preset in
                        Button {
                            viewModel.filterSettings.preset = preset
                        } label: {
                            Text(preset.title)
                                .padding(.horizontal, 14).padding(.vertical, 9)
                                .background(viewModel.filterSettings.preset == preset ? Color.accentColor : Color.secondary.opacity(0.15), in: Capsule())
                                .foregroundStyle(viewModel.filterSettings.preset == preset ? Color.white : Color.primary)
                        }
                        .buttonStyle(.plain)
                        .disabled(preset == .custom && viewModel.importedLUT == nil)
                    }
                }
            }
            if let lut = viewModel.importedLUT, viewModel.filterSettings.preset == .custom {
                Text(lut.title).font(.caption).foregroundStyle(.secondary)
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
                Button("重置") { viewModel.filterSettings = FilterSettings() }
            }
            .font(.subheadline)
            .disabled(viewModel.isPhotoBusy)

            Toggle("拍照后自动接收原图并套用滤镜", isOn: $viewModel.automaticallyReceivePhotos)
                .disabled(viewModel.isPhotoBusy)
            Toggle("导出后同时保存到系统相册", isOn: $viewModel.automaticallySaveToPhotos)
            HStack(alignment: .top) {
                if viewModel.isPhotoBusy { ProgressView().controlSize(.small) }
                Text(viewModel.photoStatus).font(.caption).frame(maxWidth: .infinity, alignment: .leading)
                Button("重新检查") { viewModel.preparePhotoReception() }
                    .font(.caption)
                    .disabled(viewModel.cameraStatus != "connected" || viewModel.isPhotoBusy)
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
            Text("滤镜作用于手机预览和导出照片；相机 SD 卡保留相机原文件。首版处理原尺寸 JPEG，RAW+JPEG 请只传 JPEG。")
                .font(.caption).foregroundStyle(.secondary)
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

struct PhotoReview: View {
    @ObservedObject var viewModel: CameraViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var share: PhotoShareItem?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let image = viewModel.latestPhotoPreview {
                        Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 440)
                    }
                    if let photo = viewModel.latestPhoto {
                        Text("\(photo.width) × \(photo.height) · \(photo.filterTitle)").font(.headline)
                        Button("保存滤镜图到系统相册") { viewModel.saveLatestPhotoToLibrary() }
                            .buttonStyle(.borderedProminent)
                        HStack {
                            Button("分享滤镜图") { share = PhotoShareItem(url: photo.filteredURL) }
                            Spacer()
                            Button("分享原文件") { share = PhotoShareItem(url: photo.originalURL) }
                        }
                        .buttonStyle(.bordered)
                        Button("按当前滤镜重新导出") { viewModel.reprocessLatestPhoto() }
                            .disabled(viewModel.isPhotoBusy)
                        Text(viewModel.photoStatus).font(.caption)
                        if let error = viewModel.photoError { Text(error).font(.caption).foregroundStyle(.red) }
                        Text("原文件与导出图也可在“文件 → 我的 iPhone → ZV-E10 Monitor → ZVE10Photos”中找到。重新导出始终使用原文件，不会反复处理上一张滤镜图。")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.padding()
            }
            .navigationTitle("原尺寸照片")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { dismiss() } } }
        }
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
