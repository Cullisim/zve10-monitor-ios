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
    @ObservedObject var viewModel: CameraViewModel
    @StateObject private var motion = MonitorMotionModel()
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("monitorFillScreen") private var fillsScreen = false
    @AppStorage("monitorShowParameters") private var showsParameters = true
    @AppStorage("monitorShowPhoneLevel") private var showsLevel = true
    @AppStorage("monitorRotationMode") private var rotationModeRaw = MonitorRotationMode.automatic.rawValue
    @State private var interfaceOrientation = MonitorScreenOrientation.portrait
    @State private var areControlsVisible = true
    @State private var rotationError: String?
    @State private var showsFilters = false
    @State private var showsPhoto = false
    @State private var isPaletteVisible = true

    private var rotationMode: MonitorRotationMode { MonitorRotationMode(rawValue: rotationModeRaw) ?? .automatic }
    private var levelReading: PhoneLevelReading? {
        motion.gravity.flatMap { PhoneLevelReading(gravity: $0, orientation: interfaceOrientation) }
    }

    var body: some View {
        GeometryReader { geometry in
            let portrait = geometry.size.height > geometry.size.width
            ZStack {
                Color.black.ignoresSafeArea()
                LiveViewImage(image: viewModel.previewImage, contentMode: fillsScreen ? .fill : .fit)
                    .ignoresSafeArea().contentShape(Rectangle())
                    .onTapGesture { withAnimation(.easeInOut(duration: 0.15)) { areControlsVisible.toggle() } }
                    .overlay { PhotoReviewFlash(viewModel: viewModel) }
                if showsLevel, areControlsVisible, portrait {
                    PhoneLevelOverlay(reading: levelReading, status: motion.error)
                }
                if areControlsVisible { controls(portrait: portrait) }
            }
        }
        .preferredColorScheme(.dark)
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .sheet(isPresented: $showsFilters) {
            NavigationStack {
                ScrollView { FilterControls(viewModel: viewModel).padding() }
                    .navigationTitle("监看与滤镜").navigationBarTitleDisplayMode(.inline)
                    .toolbar { ToolbarItem(placement: .confirmationAction) { Button("完成") { showsFilters = false } } }
            }
        }
        .sheet(isPresented: $showsPhoto) { PhotoReview(viewModel: viewModel) }
        .background {
            MonitorOrientationDriver(isSceneActive: scenePhase == .active, mode: rotationMode, gravity: motion.gravity,
                                     onOrientation: { interfaceOrientation = $0 }, onError: { rotationError = $0 })
                .frame(width: 0, height: 0)
        }
        .onAppear { if scenePhase == .active { motion.start() } }
        .onDisappear { motion.stop() }
        .onChange(of: scenePhase) { _, phase in if phase == .active { motion.start() } else { motion.stop() } }
        .onChange(of: viewModel.cameraStatus) { _, status in if status != "connected" { dismiss() } }
        .onChange(of: viewModel.isLiveview) { _, live in if !live { dismiss() } }
    }

    private func controls(portrait: Bool) -> some View {
        VStack(spacing: 8) {
            if portrait {
                HStack { cameraLabel; Spacer(minLength: 0); settingsButton; closeButton }
                HStack { parameterButton; paletteButton; Spacer(minLength: 0); fillButton }
            } else {
                HStack {
                    cameraLabel; Spacer(minLength: 0)
                    parameterButton; paletteButton; settingsButton; fillButton; closeButton
                }
            }
            if showsParameters || (showsLevel && !portrait) {
                HStack(alignment: .top, spacing: 8) {
                    if showsParameters {
                        CameraParameterOverlay(telemetry: viewModel.cameraTelemetry, filterTitle: viewModel.monitorFilterTitle,
                                               intensity: viewModel.filterSettings.intensity,
                                               isBusy: viewModel.isReceivingPhoto || viewModel.isProcessingPhoto,
                                               isPreviewCurrent: viewModel.isPreviewCurrent, compact: !portrait)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    } else { Spacer(minLength: 0) }
                    if showsLevel, !portrait {
                        PhoneLevelOverlay(reading: levelReading, status: motion.error, compact: true)
                    }
                }
            }
            Spacer(minLength: 0)
            if isPaletteVisible {
                LiveFilterPicker(viewModel: viewModel, compact: true, showsStrength: false)
                    .padding(.horizontal, 10).padding(.vertical, 7)
                    .background(.black.opacity(0.55), in: RoundedRectangle(cornerRadius: 12))
            }
            if portrait {
                status.frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    Color.clear.frame(width: 64, height: 46)
                    Spacer(minLength: 0); shutter; Spacer(minLength: 0)
                    portraitPhotoButton
                }
            } else {
                HStack(spacing: 14) {
                    status.frame(maxWidth: 210, alignment: .leading)
                    Spacer(minLength: 0); shutter; Spacer(minLength: 0)
                    if viewModel.latestPhoto != nil {
                        LatestPhotoButton(viewModel: viewModel) { showsPhoto = true }.frame(maxWidth: 170, alignment: .trailing)
                    } else { Color.clear.frame(width: 110, height: 42) }
                }
            }
            Text(rotationError.map { "旋转未完成：\($0)；可关闭系统方向锁定后重试" }
                 ?? "\(rotationMode.title) · \(fillsScreen ? "铺满会裁切边缘" : "完整画面") · 点按隐藏按钮")
                .font(.caption2).lineLimit(2).multilineTextAlignment(.center)
                .padding(.horizontal, 10).padding(.vertical, 3)
                .background(.black.opacity(0.65), in: Capsule()).allowsHitTesting(false)
        }
        .padding(portrait ? 12 : 10)
        .foregroundStyle(.white)
    }

    private var cameraLabel: some View {
        Label(viewModel.cameraName, systemImage: "camera").lineLimit(1).frame(maxWidth: 140, alignment: .leading)
            .font(.caption).padding(.horizontal, 10).padding(.vertical, 7)
            .background(.black.opacity(0.65), in: Capsule())
    }
    private var parameterButton: some View {
        Button { showsParameters.toggle() } label: { chip("参数", "info.circle") }
            .buttonStyle(.plain).accessibilityLabel(showsParameters ? "隐藏拍摄参数" : "显示拍摄参数")
    }
    private var paletteButton: some View {
        Button { isPaletteVisible.toggle() } label: { chip("滤镜", "camera.filters") }.buttonStyle(.plain)
    }
    private var settingsButton: some View {
        Button { showsFilters = true } label: {
            Image(systemName: "gearshape").padding(8).background(.black.opacity(0.65), in: Circle())
        }.buttonStyle(.plain).accessibilityLabel("旋转、水平仪、滤镜与自动保存设置")
    }
    private var fillButton: some View {
        Button { fillsScreen.toggle() } label: {
            chip(fillsScreen ? "完整画面" : "铺满屏幕", fillsScreen ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right")
        }.buttonStyle(.plain).accessibilityHint("铺满会裁切边缘；完整画面保留全部取景范围")
    }
    private var closeButton: some View {
        Button { dismiss() } label: { chip("关闭", "xmark") }.buttonStyle(.plain)
    }
    private func chip(_ title: String, _ icon: String) -> some View {
        Label(title, systemImage: icon).font(.caption).lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 7).background(.black.opacity(0.65), in: Capsule())
    }
    private var status: some View {
        HStack(spacing: 6) {
            if viewModel.isPhotoBusy || viewModel.isWaitingForPhoto { ProgressView().tint(.white) }
            Text(viewModel.photoError ?? viewModel.photoStatus).font(.caption2).lineLimit(2)
        }.padding(8).background(.black.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
    }
    private var shutter: some View {
        Button { viewModel.capture() } label: {
            ZStack {
                Circle().stroke(.white, lineWidth: 3).frame(width: 62, height: 62)
                Circle().fill(.white).frame(width: 50, height: 50)
            }
        }.buttonStyle(.plain).disabled(!viewModel.canCapture).opacity(viewModel.canCapture ? 1 : 0.45)
            .accessibilityLabel("拍照并接收原尺寸照片")
    }
    @ViewBuilder private var portraitPhotoButton: some View {
        if viewModel.latestPhoto != nil {
            Button { showsPhoto = true } label: {
                if let image = viewModel.latestPhotoPreview {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: 58, height: 46)
                        .clipped().clipShape(RoundedRectangle(cornerRadius: 6))
                } else { Image(systemName: "photo").frame(width: 58, height: 46) }
            }.buttonStyle(.plain).frame(width: 64).accessibilityLabel("查看最近成片")
        } else { Color.clear.frame(width: 64, height: 46) }
    }
}
