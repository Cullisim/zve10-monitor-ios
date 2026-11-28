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
    @AppStorage("monitorShowParameters") private var showsParameters = true
    @State private var areControlsVisible = true
    @State private var rotationError: String?
    @State private var showsFilters = false
    @State private var showsPhoto = false
    @State private var isPaletteVisible = true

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
                .overlay { PhotoReviewFlash(viewModel: viewModel) }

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

                        Button { showsParameters.toggle() } label: {
                            Label("参数", systemImage: "info.circle")
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(.black.opacity(0.65), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(showsParameters ? "隐藏拍摄参数" : "显示拍摄参数")

                        Button { isPaletteVisible.toggle() } label: {
                            Label("滤镜", systemImage: "camera.filters")
                                .padding(.horizontal, 12).padding(.vertical, 8)
                                .background(.black.opacity(0.65), in: Capsule())
                        }.buttonStyle(.plain)

                        Button { showsFilters = true } label: {
                            Image(systemName: "gearshape")
                                .padding(9).background(.black.opacity(0.65), in: Circle())
                        }.buttonStyle(.plain).accessibilityLabel("监看、滤镜与自动保存设置")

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
                            Label("关闭", systemImage: "xmark")
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(.black.opacity(0.65), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Close full-screen live view")
                    }

                    if showsParameters {
                        CameraParameterOverlay(telemetry: viewModel.cameraTelemetry,
                                               filterTitle: viewModel.monitorFilterTitle,
                                               intensity: viewModel.filterSettings.intensity,
                                               isBusy: viewModel.isReceivingPhoto || viewModel.isProcessingPhoto,
                                               isPreviewCurrent: viewModel.isPreviewCurrent, compact: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Spacer()

                    if isPaletteVisible {
                        LiveFilterPicker(viewModel: viewModel, compact: true, showsStrength: false)
                            .padding(.horizontal, 10).padding(.vertical, 7)
                            .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
                    }

                    HStack(spacing: 14) {
                        if viewModel.isPhotoBusy || viewModel.isWaitingForPhoto { ProgressView().tint(.white) }
                        Text(viewModel.photoError ?? viewModel.photoStatus)
                            .font(.caption2).lineLimit(2).frame(maxWidth: 210, alignment: .leading)
                            .padding(8).background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
                        Spacer(minLength: 0)
                        Button { viewModel.capture() } label: {
                            ZStack {
                                Circle().stroke(.white, lineWidth: 3).frame(width: 62, height: 62)
                                Circle().fill(.white).frame(width: 50, height: 50)
                            }
                        }
                        .buttonStyle(.plain)
                        .disabled(!viewModel.canCapture)
                        .opacity(viewModel.canCapture ? 1 : 0.45)
                        .accessibilityLabel("拍照并接收原尺寸照片")
                        Spacer(minLength: 0)
                        if viewModel.latestPhoto != nil {
                            LatestPhotoButton(viewModel: viewModel) { showsPhoto = true }
                                .frame(maxWidth: 170, alignment: .trailing)
                        } else { Color.clear.frame(width: 110, height: 42) }
                    }

                    Text(rotationError != nil
                         ? "请关闭竖排方向锁定，再横放手机"
                         : fillsScreen ? "铺满模式会裁切部分画面 · 点按隐藏按钮" : "完整画面 · 点按隐藏按钮")
                        .font(.caption2)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 3)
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
