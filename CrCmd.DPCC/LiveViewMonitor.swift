import SwiftUI
import UIKit

/// Fit preserves the entire camera frame. Fill deliberately crops the edges
/// when the camera and display have different aspect ratios.
struct LiveViewImage: View {
    let jpegData: Data
    var contentMode: ContentMode = .fit

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black

                if let image = UIImage(data: jpegData) {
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

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            LiveViewImage(jpegData: viewModel.jpegData, contentMode: fillsScreen ? .fill : .fit)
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
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(.black.opacity(0.65), in: Capsule())

                        Spacer()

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
