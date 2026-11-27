import SwiftUI
import UIKit

/// Shows the entire camera frame, including when the preview and screen have
/// different aspect ratios. Black bars preserve the original field of view.
struct LiveViewImage: View {
    let jpegData: Data

    var body: some View {
        GeometryReader { geometry in
            ZStack {
                Color.black

                if let image = UIImage(data: jpegData) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .frame(width: geometry.size.width, height: geometry.size.height)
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
    @State private var areControlsVisible = true

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            LiveViewImage(jpegData: viewModel.jpegData)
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

                    Text("Rotate for landscape · Tap the image to hide controls")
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
