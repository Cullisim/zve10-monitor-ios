import Foundation
import Combine
import SwiftUI
import UIKit

enum CameraConnectionMode: String, CaseIterable, Identifiable {
    case usb = "USB"
    case ip = "IP"

    var id: String { rawValue }
}

final class CameraViewModel: ObservableObject {

    // 1st line
    @Published var cameraName: String = "(none)"
    @Published var cameraStatus: String = "idle"
    @Published var jpegData: Data = Data()
    @Published var previewImage: UIImage?
    @Published var filterThumbnails: [FilterPreset: UIImage] = [:]
    @Published var isPreviewCurrent = false
    @Published var isWaitingForPhoto = false
    @Published var isConnecting = false
    @Published var autoToneEnabled = false {
        didSet {
            UserDefaults.standard.set(autoToneEnabled, forKey: "autoToneEnabled")
            autoTonePreferencesDidChange(resetAnalysis: true)
        }
    }
    @Published var autoToneStrength: Double = 0.7 {
        didSet {
            UserDefaults.standard.set(autoToneStrength, forKey: "autoToneStrength")
            autoTonePreferencesDidChange(resetAnalysis: false)
        }
    }
    @Published var autoToneError: String?
    @Published var autoToneAnalysisMS: Double?
    @Published var portraitSettings = PortraitSettings() {
        didSet {
            if let data = try? JSONEncoder().encode(portraitSettings.safe) { UserDefaults.standard.set(data, forKey: "portraitSettings") }
            previewRevision += 1
            isPreviewCurrent = false
            lastThumbnailsAt = .distantPast
            renderCurrentPreview()
        }
    }
    @Published var portraitFaceCount: Int?
    @Published var photoSaveTracker = PhotoSaveTracker()
    @Published var libraryPermissionDenied = false
    @Published var filterSettings = FilterSettings() {
        didSet {
            if let data = try? JSONEncoder().encode(filterSettings) { UserDefaults.standard.set(data, forKey: "monitorFilterSettings") }
            previewRevision += 1
            isPreviewCurrent = false
            renderCurrentPreview()
        }
    }
    @Published var importedLUT: CubeLUT?
    @Published var bundledLUTs: [FilterPreset: CubeLUT] = [:]
    @Published var photoStatus = "连接相机后自动准备原尺寸 JPEG 接收"
    @Published var photoReceptionReady = false
    @Published var usesManualPhotoReception = false
    @Published var photoReceptionDiagnostics = ""
    @Published var cameraTelemetry = CameraTelemetry()
    @Published var isConfiguringPhotos = false
    @Published var isCapturingPhoto = false
    @Published var isReceivingPhoto = false
    @Published var isProcessingPhoto = false
    @Published var isReadingImport = false
    @Published var latestPhoto: ProcessedPhoto?
    @Published var latestPhotoPreview: UIImage?
    @Published var photoError: String?
    @Published var automaticallyReceivePhotos = true {
        didSet {
            UserDefaults.standard.set(automaticallyReceivePhotos, forKey: "automaticallyReceivePhotos")
            if automaticallyReceivePhotos, cameraStatus == "connected" { preparePhotoReception() }
        }
    }
    @Published var automaticallySaveToPhotos = true {
        didSet { UserDefaults.standard.set(automaticallySaveToPhotos, forKey: "automaticallySaveToPhotos") }
    }
    @Published var automaticallyReviewPhotos = true {
        didSet { UserDefaults.standard.set(automaticallyReviewPhotos, forKey: "automaticallyReviewPhotos") }
    }

    // 2nd line
	@Published var isLiveview = false
    @Published var connectionMode: CameraConnectionMode = .usb
    @Published var ipAddress: String = "192.168.1.xx"

    // 3rd line
    @Published var codeHex: String = "5007"

    // 4th line
    @Published var dpParams: String = ""

    // 5th line
    @Published var modeInput: ModeInput = .Disabled
    @Published var dpSetVal: String = "0"

    // 6th line
    @Published var logText: String = ""

    let manager = CameraManager()
    let imageProcessor = ImageProcessingService()
    var photoTimer: Timer?
    var connectionID = UUID()
    var previewRevision = 0
    var isRenderingPreview = false
    var displayedLook: CaptureLook?
    var pendingCaptureLook: CaptureLook?
    var photoWaitTask: Task<Void, Never>?
    var isRenderingThumbnails = false
    var lastThumbnailsAt = Date.distantPast
    var recentPhotoIDs: [String] = []
    var lastPreviewError: String?
    var autoToneTracker = AutoToneTracker()
    private var lvTimer: Timer?
    private var isLiveviewBusy = false

    init() {
        if let data = UserDefaults.standard.data(forKey: "portraitSettings"),
           let settings = try? JSONDecoder().decode(PortraitSettings.self, from: data) { portraitSettings = settings.safe }
        autoToneEnabled = UserDefaults.standard.bool(forKey: "autoToneEnabled")
        if UserDefaults.standard.object(forKey: "autoToneStrength") != nil {
            autoToneStrength = AutoToneProfile.bounded(UserDefaults.standard.double(forKey: "autoToneStrength"), 0, 1)
        }
        if let data = UserDefaults.standard.data(forKey: "monitorFilterSettings"),
           let settings = try? JSONDecoder().decode(FilterSettings.self, from: data) { filterSettings = settings }
        if UserDefaults.standard.object(forKey: "automaticallyReceivePhotos") != nil {
            automaticallyReceivePhotos = UserDefaults.standard.bool(forKey: "automaticallyReceivePhotos")
        }
        if UserDefaults.standard.object(forKey: "automaticallySaveToPhotos") != nil {
            automaticallySaveToPhotos = UserDefaults.standard.bool(forKey: "automaticallySaveToPhotos")
        }
        if UserDefaults.standard.object(forKey: "automaticallyReviewPhotos") != nil {
            automaticallyReviewPhotos = UserDefaults.standard.bool(forKey: "automaticallyReviewPhotos")
        }
        photoSaveTracker = PhotoSaveTracker(savedIdentifiers: UserDefaults.standard.stringArray(forKey: "savedPhotoExportIDs") ?? [])
        refreshSavePermission()
        Task {
            importedLUT = await imageProcessor.loadLUT()
            do { bundledLUTs = try await imageProcessor.loadBundledLUTs() }
            catch { photoError = "内置滤镜加载失败：" + error.localizedDescription }
            if filterSettings.preset == .custom, importedLUT == nil { filterSettings.preset = .original }
            if filterSettings.preset.bundledFilename != nil, bundledLUTs[filterSettings.preset] == nil {
                filterSettings.preset = .original
            }
            previewRevision += 1
            isPreviewCurrent = false
            lastThumbnailsAt = .distantPast
            renderCurrentPreview()
        }
        manager.onCameraNameChanged = { [weak self] name in
            DispatchQueue.main.async {
                self?.cameraName = name
            }
        }

        manager.onStatusChanged = { [weak self] status in
            DispatchQueue.main.async {
                self?.stopTimer()
                self?.cameraStatus = status
                if status == "camera removed" || status == "open failed" || status == "device error" || status.hasPrefix("传输超时") {
                    self?.isConnecting = false
                }
                self?.connectionID = UUID()
                self?.photoReceptionReady = false
                self?.isConfiguringPhotos = false
                self?.isCapturingPhoto = false
                self?.isReceivingPhoto = false
                self?.resetPreviewSession()
            }
        }

        manager.onLog = { [weak self] line in
            self?.outputLog(line)
        }

        manager.onDpUpdated = { [weak self] in
            guard let self else { return }
            self.cameraTelemetry = CameraTelemetry(records: self.manager.monitoringProperties)
            self.updateDPCC()
        }
        manager.onPhotoAvailable = { [weak self] in self?.receiveQueuedPhoto() }
        manager.onCaptureDetected = { [weak self] in
            guard let self, self.pendingCaptureLook == nil, !self.isReceivingPhoto, !self.isProcessingPhoto else { return }
            self.pendingCaptureLook = self.snapshotDisplayedLook()
        }
    }

    func connect() {
        guard !isConnecting, cameraStatus != "connected" else { return }
        isConnecting = true
        let mode = connectionMode
        let host = ipAddress.trimmingCharacters(in: .whitespacesAndNewlines)

        manager.connectSequence(mode: mode, ipAddress: host) { result in
			if result {
			    DispatchQueue.main.async {
	                self.cameraStatus = "connected"
                    self.isConnecting = false
                    self.isLiveview = true
	                self.outputLog("connected")
	                self.startTimer()
                    self.startPhotoMonitoring()
			    }
			} else {
				self.isConnecting = false
				self.disconnect()
			}
        }
    }

    func disconnect() {
        manager.disconnectSequence() { result in
		    DispatchQueue.main.async {
                self.stopTimer()
                self.cameraStatus = "disconnected"
                self.isConnecting = false
                self.connectionID = UUID()
                self.resetPreviewSession()
                self.outputLog("disconnected")
			}
        }
    }

    func startTimer() {
        lvTimer?.invalidate()
        lvTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 20.0, repeats: true) { [weak self] _ in
            self?.targetFunc()
        }
    }

    func stopTimer() {
        lvTimer?.invalidate()
        lvTimer = nil
        isLiveviewBusy = false
        photoTimer?.invalidate()
        photoTimer = nil
    }

    private func targetFunc() {
        guard isLiveview, !isLiveviewBusy, !isPhotoBusy, cameraStatus == "connected" else { return }

        isLiveviewBusy = true
        let requestConnection = connectionID
		manager.liveview() { [weak self] result, lvData in
		    DispatchQueue.main.async {
		        guard let self else { return }
                guard self.connectionID == requestConnection else { return }
		        self.isLiveviewBusy = false

		        guard self.isLiveview, result, let lvData else { return }
                self.jpegData = lvData
                self.renderCurrentPreview()
		    }
			return
		}
    }

    func toggleLiveview() {
		isLiveview.toggle()
    }

	func updateDPCC_work() -> String? {
        guard let pcode = UInt16(codeHex, radix: 16) else { return nil }
        guard let param = manager.getDPCC(pcode) else { return nil }
		var _modeInput: ModeInput = .Disabled

        var text = ""
        if param.cc_dp {
	        text = String(describing: param.formflag) + "="
                + param.enums.map {String($0)}.joined(separator: ",")
	    	_modeInput = .CC
		} else if param.datatype == PTP_DT.STR {
        	text = "mode=" + String(describing: param.modeRW)
        } else {
        	text = "current=" + String(param.current) + String(format: "(0x%X)\n", param.current)
        		+ "mode=" + String(describing: param.modeRW) + "\n"
        		+ String(describing: param.formflag) + "="
                + param.enums.map {String($0)}.joined(separator: ",")
			if param.modeRW == .RW { _modeInput = .DP }
        }
    	DispatchQueue.main.async { self.modeInput = _modeInput }
		return text
	}

    var canConnect: Bool {
        switch connectionMode {
        case .usb:
            return cameraName != "(none)"
        case .ip:
            return !ipAddress.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
    }

    func updateDPCC() {
		guard let text = updateDPCC_work() else { return }
    	DispatchQueue.main.async { self.dpParams = text }
    }

    func setDPCC() {
        guard let pcode = UInt16(codeHex, radix: 16) else { return }

	    if dpSetVal.hasPrefix("0x") || dpSetVal.hasPrefix("0X") {
			guard let setVal = Int64(String(dpSetVal.dropFirst(2)), radix: 16) else {return}
		    _ = manager.setDPCC(pcode, setVal)
	    } else {
			guard let setVal = Int64(dpSetVal) else {return}
		    _ = manager.setDPCC(pcode, setVal)
	    }
    }

    func setDP(_ type: TypeIncDec) {
        guard let pcode = UInt16(codeHex, radix: 16) else { return }
	    manager.setDP(pcode, type)
    }

    func setCC(_ val: Int64) {
        guard let pcode = UInt16(codeHex, radix: 16) else { return }
	    manager.setCC(pcode, val)
    }

    func setCC(_ val1: Int64, _ val2: Int64) {
        guard let pcode = UInt16(codeHex, radix: 16) else { return }
	    manager.setCC(pcode, val1)
		DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(30)) {
		    self.manager.setCC(pcode, val2)
		}
    }

    func describingDPCC(_ codeStr: String) -> String {
		guard let pcode = UInt16(codeStr, radix: 16) else { return "(unknown)" }

		guard let dp_enum = DPC(rawValue: pcode) else {
			guard let cc_enum = PTP_CC(rawValue: pcode) else { return "(unknown)" }
			return String(describing: cc_enum)
		}
		return String(describing: dp_enum)
    }

	func listcc() {
		manager.listcc()
	}

	func setupCamera() {
        preparePhotoReception()
	}

	func capture() {
        captureFilteredPhoto()
	}

    func outputLog(_ line: String) {
		//guard let self = self else { return }
        DispatchQueue.main.async {
            if self.logText.isEmpty {
                self.logText = line
            } else {
                self.logText += "\n" + line
                if self.logText.count > 20000 { self.logText = String(self.logText.suffix(16000)) }
            }
            print(line)
        }
    }
}
