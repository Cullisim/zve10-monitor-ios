import SwiftUI

struct ContentView: View {
    @StateObject private var vm = CameraViewModel()
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("autoOpenMonitor") private var autoOpenMonitor = true
    @AppStorage("monitorShowParameters") private var showsParameters = true
    @State private var isMonitorPresented = false
    @State private var showsPhoto = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                connectionControls
                preview
                LiveFilterPicker(viewModel: vm)
                captureControls
                if vm.latestPhoto != nil {
                    LatestPhotoButton(viewModel: vm) { showsPhoto = true }
                }
                DisclosureGroup("滤镜与保存设置") {
                    VStack(alignment: .leading, spacing: 12) {
                        Toggle("连接后自动横屏监看", isOn: $autoOpenMonitor)
                        FilterControls(viewModel: vm, showsPresetSelection: false)
                    }.padding(.top, 12)
                }
                DisclosureGroup("相机高级参数与日志") {
                    AdvancedCameraControls(viewModel: vm).padding(.top, 12)
                }
            }.padding()
        }
        .background(Color(.systemGroupedBackground))
        .fullScreenCover(isPresented: $isMonitorPresented) { LiveViewMonitor(viewModel: vm) }
        .sheet(isPresented: $showsPhoto) { PhotoReview(viewModel: vm) }
        .onChange(of: vm.cameraStatus) { _, status in
            if status == "connected", autoOpenMonitor { isMonitorPresented = true }
        }
        .onChange(of: scenePhase) { _, phase in if phase == .active { vm.refreshSavePermission() } }
    }

    private var connectionControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("ZV-E10 Monitor").font(.title2.bold())
                Spacer()
                Circle().fill(vm.cameraStatus == "connected" ? Color.green : Color.secondary).frame(width: 8, height: 8)
                Text(vm.cameraStatus == "connected" ? "已连接" : "未连接").font(.caption)
            }
            HStack {
                Picker("连接", selection: $vm.connectionMode) {
                    ForEach(CameraConnectionMode.allCases) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented).frame(width: 115)
                    .disabled(vm.cameraStatus == "connected" || vm.isConnecting)
                if vm.connectionMode == .ip {
                    TextField("相机 IP", text: $vm.ipAddress).textFieldStyle(.roundedBorder)
                        .keyboardType(.numbersAndPunctuation).textInputAutocapitalization(.never)
                        .disabled(vm.cameraStatus == "connected")
                }
                Spacer(minLength: 4)
                Button(vm.isConnecting ? "连接中…" : vm.cameraStatus == "connected" ? "断开" : "连接相机") {
                    if vm.cameraStatus == "connected" { vm.disconnect() } else { vm.connect() }
                }
                .buttonStyle(.borderedProminent).disabled(!vm.canConnect || vm.isConnecting)
            }
            if vm.cameraName != "(none)" { Text(vm.cameraName).font(.caption).foregroundStyle(.secondary) }
        }
    }

    private var preview: some View {
        LiveViewImage(image: vm.previewImage)
            .aspectRatio(vm.previewImage.map { $0.size.width / max(1, $0.size.height) } ?? (16.0 / 9.0), contentMode: .fit)
            .overlay(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 7) {
                    if vm.previewImage != nil {
                        Text(showsParameters ? (vm.isLiveview ? "实时" : "已暂停") : "\(vm.isLiveview ? "实时" : "已暂停") · \(vm.monitorFilterTitle)")
                            .font(.caption.bold()).padding(8).background(.black.opacity(0.6), in: Capsule()).foregroundStyle(.white)
                    }
                    if showsParameters, vm.cameraStatus == "connected" {
                        CameraParameterOverlay(telemetry: vm.cameraTelemetry, filterTitle: vm.monitorFilterTitle,
                                               intensity: vm.filterSettings.intensity,
                                               isBusy: vm.isReceivingPhoto || vm.isProcessingPhoto,
                                               isPreviewCurrent: vm.isPreviewCurrent)
                    }
                }.padding(8)
            }
            .overlay { PhotoReviewFlash(viewModel: vm) }
            .overlay(alignment: .bottomTrailing) {
                Button { isMonitorPresented = true } label: {
                    Label("横屏监看", systemImage: "arrow.up.left.and.arrow.down.right")
                        .font(.caption).padding(9).background(.black.opacity(0.65), in: Capsule())
                }.foregroundStyle(.white).padding(8).disabled(vm.cameraStatus != "connected")
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
    }

    private var captureControls: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(vm.isLiveview ? "暂停取景" : "继续取景") { vm.toggleLiveview() }
                    .buttonStyle(.bordered).disabled(vm.cameraStatus != "connected" || vm.isPhotoBusy)
                Spacer()
                Button {
                    vm.capture()
                } label: {
                    Label(vm.isWaitingForPhoto ? "等待相机照片…" : vm.automaticallySaveToPhotos ? "拍照并自动保存" : "拍照并导出", systemImage: "camera.fill")
                }.buttonStyle(.borderedProminent).disabled(!vm.canCapture)
            }
            HStack(alignment: .top) {
                if vm.isPhotoBusy || vm.isWaitingForPhoto { ProgressView().controlSize(.small) }
                Text(vm.photoError ?? vm.photoStatus).font(.caption)
            }
            if vm.libraryPermissionDenied {
                Button("开启相册权限") { vm.openPhotoPermissionSettings() }.font(.caption)
            }
        }
    }
}

private struct AdvancedCameraControls: View {
    @ObservedObject var viewModel: CameraViewModel
    private let codes = ["D20D", "5007", "5010", "D21E", "500E"]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("参数", selection: $viewModel.codeHex) {
                ForEach(codes, id: \.self) { Text(viewModel.describingDPCC($0)).tag($0) }
            }.onChange(of: viewModel.codeHex) { _, _ in viewModel.updateDPCC() }
            HStack {
                TextField("参数代码", text: $viewModel.codeHex).textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("读取") { viewModel.updateDPCC() }
                Button("listCC") { viewModel.listcc() }
            }
            Text(viewModel.dpParams).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
            HStack {
                if viewModel.modeInput == .DP {
                    Button("min") { viewModel.setDP(.Min) }
                    Button("−") { viewModel.setDP(.Dec) }
                    Button("+") { viewModel.setDP(.Inc) }
                    Button("max") { viewModel.setDP(.Max) }
                } else if viewModel.modeInput == .CC {
                    Button("set(2→1)") { viewModel.setCC(2, 1) }
                    Button("set(2)") { viewModel.setCC(2) }
                    Button("set(1)") { viewModel.setCC(1) }
                }
            }
            HStack {
                TextField("参数值", text: $viewModel.dpSetVal).textFieldStyle(.roundedBorder)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("set") { viewModel.setDPCC() }
            }
            ScrollView {
                Text(viewModel.logText).font(.system(.caption2, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
            }.frame(height: 180)
        }.disabled(viewModel.cameraStatus != "connected" || viewModel.isPhotoBusy)
    }
}

#Preview { ContentView() }
