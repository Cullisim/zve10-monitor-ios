import SwiftUI
import UIKit

/// Fit preserves the entire camera frame. Fill deliberately crops the edges
/// when the camera and display have different aspect ratios.
struct LiveViewImage: View {
    let image: UIImage?
    var contentMode: ContentMode = .fit

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black

                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .aspectRatio(contentMode: contentMode)
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                        .accessibilityLabel("Camera live view")
                } else {
                    ProgressView("Waiting for camera image…")
                        .tint(.white)
                        .foregroundStyle(.white)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }
}

struct LiveViewMonitor: View {
    // Reuse the existing session. Entering full screen must not open another
    // camera connection or start a second live-view timer.
    @ObservedObject var viewModel: CameraViewModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("monitorFillScreen") private var fillsScreen = false
    @State private var areControlsVisible = true
    @State private var rotationError: String?
    @State private var showsFilters = false
    @State private var showsPhoto = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            LiveViewImage(image: viewModel.previewImage, contentMode: fillsScreen ? .fill : .fit)
                .ignoresSafeArea()
                .contentShape(Rectangle())
                .onTapGesture {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        areControlsVisible.toggle()
                    }
                }

            if areControlsVisible {
                VStack {
                    HStack {
                        Label(viewModel.cameraName, systemImage: "camera")
                            .lineLimit(1)
                            .frame(maxWidth: 150, alignment: .leading)
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.black.opacity(0.65), in: Capsule())

                        Spacer()

                        Button { showsFilters = true } label: {
                            Label("滤镜", systemImage: "camera.filters")
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(.black.opacity(0.65), in: Capsule())
                        }.buttonStyle(.plain)

                        Button {
                            fillsScreen.toggle()
                        } label: {
                            Label(fillsScreen ? "完整画面" : "铺满屏幕",
                                  systemImage: fillsScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(.black.opacity(0.65), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint("铺满屏幕会裁切部分画面；完整画面保留全部取景范围")

                        Button {
                            dismiss()
                        } label: {
                            Label("Close", systemImage: "xmark")
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(.black.opacity(0.65), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Close full-screen live view")
                    }

                    Spacer()

                    HStack(spacing: 20) {
                        if viewModel.isPhotoBusy { ProgressView().tint(.white) }
                        Text(viewModel.photoError ?? viewModel.photoStatus)
                            .font(.caption).lineLimit(2).frame(maxWidth: 280, alignment: .leading)
                            .padding(8).background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
                        Button { viewModel.capture() } label: {
                            ZStack {
                                Circle().stroke(.white, lineWidth: 3).frame(width: 62, height: 62)
                                Circle().fill(.white).frame(width: 50, height: 50)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(viewModel.isPhotoBusy || viewModel.cameraStatus != "connected")
                        .accessibilityLabel("拍照并接收原尺寸照片")
                        if let image = viewModel.latestPhotoPreview {
                            Button { showsPhoto = true } label: {
                                Image(uiImage: image).resizable().scaledToFill()
                                    .frame(width: 52, height: 42).clipped().clipShape(RoundedRectangle(cornerRadius: 6))
                            }.buttonStyle(.plain).accessibilityLabel("查看最近导出的照片")
                        }
                    }

                    Text(rotationError != nil
                         ? "请关闭竖排方向锁定，再横放手机"
                         : fillsScreen ? "铺满模式会裁切部分画面 · 点按隐藏按钮" : "完整画面 · 点按隐藏按钮")
                        .font(.caption)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.black.opacity(0.65), in: Capsule())
                        .allowsHitTesting(false)
                }
                .padding()
                .foregroundStyle(.white)
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .sheet(isPresented: $showsFilters) {
            NavigationStack {
                ScrollView { FilterControls(viewModel: viewModel).padding() }
                    .navigationTitle("滤镜与原图").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { showsFilters = false } } }
            }
        }
        .sheet(isPresented: $showsPhoto) { PhotoReview(viewModel: viewModel) }
        .background {
            MonitorLandscapeOrientation(isSceneActive: scenePhase == .active) { error in
                rotationError = error
            }
            .frame(width: 0, height: 0)
        }
        .onChange(of: viewModel.cameraStatus) { _, status in
            if status != "connected" {
                dismiss()
            }
        }
        .onChange(of: viewModel.isLiveview) { _, isLiveview in
            if !isLiveview {
                dismiss()
            }
        }
    }
}
