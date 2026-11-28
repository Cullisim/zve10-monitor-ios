import Foundation
import ImageCaptureCore
import CoreGraphics

final class CameraManager: NSObject {

    var onCameraNameChanged: ((String) -> Void)?
    var onStatusChanged: ((String) -> Void)?
    var onLog: ((String) -> Void)?
    var onDpUpdated: (() -> Void)?
    var onPhotoAvailable: (() -> Void)?
    var onCaptureDetected: (() -> Void)?

    private let browser = ICDeviceBrowser()
    private var camera: ICCameraDevice?
    private var ptpIPConnection: PTPIPConnection?
    private var activeConnectionMode: CameraConnectionMode = .usb

    private var cameraStatus: String = ""
    private var dpParams: [Param] = []
    private var ccList: Data = Data()
    private struct Command {
        let id = UUID()
        let code: PTP_OC
        let params: [UInt32]
        let data: Data?
        let completion: ((Bool, Data?) -> Void)?
    }
    private var commands: [Command] = []
    private var activeCommand: UUID?
    private var activeCommandCompletion: ((Bool, Data?) -> Void)?
    private var commandTimeout: DispatchWorkItem?
    private var transportUsable = true
    private var isFetchingProperties = false
    private var propertyCompletions: [(Bool) -> Void] = []
    private var needsFullPropertyRefresh = false
    private(set) var photoProtocolVersion: UInt16 = 300
    private var photoPropertyRecords: [UInt16: SonyPropertyRecord] = [:]
    private var photoSetupFailure = ""
    private var lastCommandFailure = ""
    var monitoringProperties: [SonyPropertyRecord] { Array(photoPropertyRecords.values) }

    var photoReceptionDiagnostics: String {
        let summary = SonyPhotoSetup.describe(Array(photoPropertyRecords.values), version: photoProtocolVersion)
        return summary + (photoSetupFailure.isEmpty ? "" : "\n失败原因：" + photoSetupFailure)
    }

    func currentZVE10ResolutionRequirement() -> PhotoResolutionRequirement {
        .zve10(imageSize: photoPropertyRecords[0xD203]?.current, aspect: photoPropertyRecords[0xD211]?.current)
    }

    private var PTPOperation_cb: ((Bool) -> Void)?
    private var PTPOperation_timeout: DispatchWorkItem?
    private var PTPOperation_dp: DPC = .UNDEF

    override init() {
        super.init()

        browser.delegate = self
        browser.browsedDeviceTypeMask = ICDeviceTypeMask.camera
        browser.start()
        updateStatus("")
    }

    private func finishPTPOperation(_ result: Bool) {
        PTPOperation_timeout?.cancel()
        PTPOperation_timeout = nil

        let cb = PTPOperation_cb
        PTPOperation_cb = nil
        cb?(result)
    }

    private func openSession(_ completion: ((Bool) -> Void)?) {
        guard let camera else {
            log("openSession(): no camera")
            completion?(false)
            return
        }

        if cameraStatus == "connected" {
            log("openSession(): already open")
            completion?(true)
            return
        }

        camera.delegate = self

        PTPOperation_timeout?.cancel()
        PTPOperation_timeout = nil
        PTPOperation_cb = completion  // didOpenSessionWithError
        log("requestOpenSession() -> \(camera.name ?? "unknown")")
        camera.requestOpenSession()
    }

    private func openIPSession(host: String, completion: ((Bool) -> Void)?) {
        let connection = PTPIPConnection(host: host, port: 15740)
        connection.onLog = { [weak self] line in
            self?.log(line)
        }
        connection.onEvent = { [weak self] eventData in
            self?.handlePTPEvent(eventData)
        }
        ptpIPConnection = connection

        log("PTP-IP connect -> \(host):15740")
        connection.connect { [weak self] result in
            guard let self else { return }
            if result {
                self.updateCameraName(host)
                self.updateStatus("disconnected")
            } else {
                self.ptpIPConnection = nil
            }
            completion?(result)
        }
    }

    private func closeSession(_ completion: ((Bool) -> Void)?) {
        guard let camera else {
            log("closeSession(): no camera")
            return
        }
        PTPOperation_timeout?.cancel()
        PTPOperation_timeout = nil
        PTPOperation_cb = completion  // didCloseSessionWithError
        log("requestCloseSession() -> \(camera.name ?? "unknown")")
        camera.requestCloseSession()
    }

    private func closeIPSession(_ completion: ((Bool) -> Void)?) {
        ptpIPConnection?.disconnect()
        ptpIPConnection = nil
        updateCameraName("(none)")
        updateStatus("disconnected")
        completion?(true)
    }

    func sendCommand(opCode: PTP_OC, params: [UInt32], outData: Data?) {
        sendCommand(opCode: opCode, params: params, outData: outData, completion: nil)
    }

    func sendCommand(opCode: PTP_OC, params: [UInt32], outData: Data?,
                     completion: ((Bool, Data?) -> Void)?)
    {
        guard transportUsable, commands.count < 128 else { completion?(false, nil); return }
        commands.append(Command(code: opCode, params: params, data: outData, completion: completion))
        startNextCommand()
    }

    private func startNextCommand() {
        guard activeCommand == nil, !commands.isEmpty, transportUsable else { return }
        let command = commands.removeFirst()
        activeCommand = command.id
        activeCommandCompletion = command.completion
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.activeCommand == command.id else { return }
            self.transportUsable = false
            self.activeCommand = nil
            self.activeCommandCompletion = nil
            self.commandTimeout = nil
            let waiting = self.commands
            self.commands.removeAll()
            command.completion?(false, nil)
            waiting.forEach { $0.completion?(false, nil) }
            self.updateStatus("传输超时，请断开相机后重新连接")
        }
        commandTimeout = timeout
        let seconds: Double = command.code == .GetObject && command.params.first != 0xFFFFC002 ? 90 : 12
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: timeout)
        performCommand(opCode: command.code, params: command.params, outData: command.data) { [weak self] ok, data in
            DispatchQueue.main.async {
                guard let self, self.activeCommand == command.id else { return }
                self.commandTimeout?.cancel()
                self.commandTimeout = nil
                self.activeCommand = nil
                self.activeCommandCompletion = nil
                command.completion?(ok, data)
                self.startNextCommand()
            }
        }
    }

    private func cancelCommandQueue() {
        transportUsable = false
        commandTimeout?.cancel()
        commandTimeout = nil
        let active = activeCommandCompletion
        activeCommandCompletion = nil
        activeCommand = nil
        let waiting = commands
        commands.removeAll()
        active?(false, nil)
        waiting.forEach { $0.completion?(false, nil) }
        finishPTPOperation(false)
        dpParams.removeAll()
        photoPropertyRecords.removeAll()
        photoSetupFailure = ""
    }

    private func performCommand(opCode: PTP_OC, params: [UInt32], outData: Data?,
                                completion: ((Bool, Data?) -> Void)?)
    {
        lastCommandFailure = ""
        if activeConnectionMode == .ip {
            guard let ptpIPConnection else {
                log("sendCommand(): no PTP-IP connection")
                completion?(false, nil)
                return
            }

            ptpIPConnection.sendOperation(opCode: opCode.rawValue, params: params, outData: outData) { [weak self] result, inData in
                if !result {
                    self?.log("PTP-IP operation failed: 0x\(self?.hex16(opCode.rawValue) ?? "0000")")
                }
                completion?(result, inData)
            }
            return
        }

        guard let camera else {
            log("sendCommand(): no camera")
            completion?(false, nil)
            return
        }
        guard cameraStatus != "connected" else {
            log("sendCommand(): session is not open")
            completion?(false, nil)
            return
        }

        let command = PTPCommandBuilder.makeCommand(
            opCode: opCode.rawValue,
            transactionID: 0,
            params: params
        )

        //log("SEND CMD opcode=0x\(hex16(opCode.rawValue)) params=[\(params.map { "0x" + hex32($0) }.joined(separator: ", "))]")

        //if let outData { log("SEND OUTDATA RAW \(outData.hexDump())") }

        // obj-c  didSendPTPCommand:inData:response:error:contextInfo:
        camera.requestSendPTPCommand(command, outData: outData) { [weak self] inData, response, error in
            guard let self else { return }

            if let error {
                self.log("PTP ERROR: \(error.localizedDescription)")
                self.lastCommandFailure = error.localizedDescription
                completion?(false, nil)
                return
            }

            //self.log("RECV RESPONSE RAW \(response.hexDump())")
            //self.log("RECV INDATA RAW \(inData.hexDump())")

            do {
                let parsed = try PTPParser.parseContainer(response)
                guard parsed.type == PTPContainerType.response.rawValue, parsed.code == 0x2001 else {
                    self.log("PTP response error: 0x\(self.hex16(parsed.code)) for 0x\(self.hex16(opCode.rawValue))")
                    self.lastCommandFailure = "相机响应 0x\(self.hex16(parsed.code))，命令 0x\(self.hex16(opCode.rawValue))"
                    completion?(false, nil)
                    return
                }
                //self.log("RECV PASS code=0x\(self.hex16(parsed.code)) params=[\(parsed.params.map { "0x" + self.hex32($0) }.joined(separator: ", "))]")

                completion?(true, inData)
            } catch {
                self.log("RECV PARSE ERROR: \(error)")
                self.lastCommandFailure = error.localizedDescription
                completion?(false, nil)
            }
        }
    }

    func connectSequence(mode: CameraConnectionMode, ipAddress: String, completion: ((Bool) -> Void)?) {
        log("connectSequence(): begin")
        transportUsable = true
        activeConnectionMode = mode

        let open: (@escaping (Bool) -> Void) -> Void = { [weak self] done in
            switch mode {
            case .usb:
                self?.openSession(done)
            case .ip:
                self?.openIPSession(host: ipAddress, completion: done)
            }
        }

        open { [weak self] result in
            guard let self, result else { completion?(false); return }

            self.sendCommand(opCode: PTP_OC.SDIO_Connect, params: [1,0,0], outData: nil) { [weak self] result, inData in
                guard let self, result else { completion?(false); return }

                self.sendCommand(opCode: PTP_OC.SDIO_Connect, params: [2,0,0], outData: nil) { [weak self] result, inData in
                    guard let self, result else { completion?(false); return }

                    self.sendCommand(opCode: PTP_OC.SDIO_GetExtDeviceInfo, params: [0x012c,1], outData: nil) { [weak self] result, inData in
                        guard let self, let inData, result else { completion?(false); return }

                        do {
                            let info = try SonyRemoteDeviceInfo(data: inData)
                            self.photoProtocolVersion = info.version
                            self.ccList = Data(info.controls.flatMap { [UInt8(truncatingIfNeeded: $0), UInt8(truncatingIfNeeded: $0 >> 8)] })
                            self.log("Sony negotiated protocol: \(info.version), properties=\(info.properties.count), controls=\(info.controls.count)")
                        } catch {
                            self.log("Sony device info: \(error.localizedDescription)")
                            completion?(false)
                            return
                        }

                        self.sendCommand(opCode: PTP_OC.SDIO_Connect, params: [3,0,0], outData: nil) { [weak self] result, inData in
                            guard let self, result else { completion?(false); return }
                            _ = self
                            completion?(true)
                            return
                        }
                    }
                }
            }
        }
    }

    func disconnectSequence(completion: ((Bool) -> Void)?) {
        log("disconnectSequence(): begin")
        cancelCommandQueue()
        switch activeConnectionMode {
        case .usb:
            closeSession(completion)
        case .ip:
            closeIPSession(completion)
        }
    }

    func getAllDP(onlyDiff: Bool = true, completion: ((Bool) -> Void)? = nil) {
        if let completion { propertyCompletions.append(completion) }
        guard !isFetchingProperties else {
            if !onlyDiff { needsFullPropertyRefresh = true }
            return
        }
        isFetchingProperties = true
        sendCommand(opCode: .SDIO_GetAllExtDevicePropInfo, params: [onlyDiff ? 1 : 0], outData: nil) { [weak self] ok, data in
            guard let self else { return }
            var success = false
            defer {
                self.isFetchingProperties = false
                if self.needsFullPropertyRefresh, self.transportUsable {
                    self.needsFullPropertyRefresh = false
                    self.getAllDP(onlyDiff: false)
                } else {
                    self.needsFullPropertyRefresh = false
                    let callbacks = self.propertyCompletions
                    self.propertyCompletions.removeAll()
                    callbacks.forEach { $0(success) }
                }
            }
            guard ok, let data else { return }
            do {
                let records = try SonyPropertyRecord.decode(data)
                if !onlyDiff { self.photoPropertyRecords.removeAll() }
                var completesOperation = false
                var photoReady = false
                for record in records {
                    self.photoPropertyRecords[record.code] = record
                    guard let code = DPC(rawValue: record.code) else { continue }
                    let index: Int
                    if let found = self.dpParams.firstIndex(where: { $0.pcode == record.code }) {
                        index = found
                    } else {
                        index = self.dpParams.count
                        self.dpParams.append(Param(pcode: record.code))
                    }
                    var value = self.dpParams[index]
                    value.datatype = PTP_DT(rawValue: record.type) ?? .UNDEF
                    value.current = record.current
                    value.formflag = Formflag(rawValue: Int(record.form)) ?? .None
                    value.enums = record.choices
                    value.currentIndex = record.choices.firstIndex(of: record.current) ?? 0
                    value.modeRW = record.isWritable(protocolVersion: self.photoProtocolVersion) ? .RW : (record.enabled == 0 ? .Invalid : .R)
                    self.dpParams[index] = value
                    if code == self.PTPOperation_dp {
                        completesOperation = code != .Focus_Indication || record.current == 2 || record.current == 6
                    }
                    if code == .Shooting_File_Info, record.current > 0x8000, record.current & 0xFF > 0 {
                        photoReady = true
                    }
                }
                success = true
                if completesOperation { self.finishPTPOperation(true) }
                self.onDpUpdated?()
                if photoReady { self.onPhotoAvailable?() }
            } catch {
                self.lastCommandFailure = "相机参数解码：" + error.localizedDescription
                self.log(self.lastCommandFailure)
            }
        }
    }

    func prepareOriginalPhotoReception(completion: @escaping (Bool, String) -> Void) {
        photoSetupFailure = ""
        Task { @MainActor in
            do {
                let report = try await SonyPhotoSetup.prepare(self)
                self.log(report.diagnostics)
                // A missing size property cannot certify original resolution.
                // ZV-E10 can still be tested with an independent JPEG size gate.
                completion(report.sizeConfirmed, report.sizeConfirmed
                           ? "原尺寸 JPEG 接收已就绪，相机同时保留照片"
                           : "相机未上报传输尺寸（D268）；可启用校验试拍，按实际 JPEG 尺寸确认")
            } catch {
                self.photoSetupFailure = error.localizedDescription
                self.log(self.photoReceptionDiagnostics)
                completion(false, error.localizedDescription)
            }
        }
    }

    func downloadQueuedPhoto(completion: @escaping (Result<(Data, PhotoObjectInfo), Error>) -> Void) {
        sendCommand(opCode: .GetObjectInfo, params: [0xFFFFC001], outData: nil) { [weak self] ok, data in
            guard let self, ok, let data else {
                completion(.failure(PhotoPipelineError.message("读取相机照片信息失败，请确认相机已设为 PC+相机")))
                return
            }
            do {
                let info = try PhotoObjectInfo(data: data)
                self.sendCommand(opCode: .GetObject, params: [0xFFFFC001], outData: nil) { ok, bytes in
                    guard ok, let bytes, bytes.count == info.byteCount else {
                        completion(.failure(PhotoPipelineError.message("照片传输未完成，未使用预览图替代；请重新拍摄或检查连接")))
                        return
                    }
                    completion(.success((bytes, info)))
                }
            } catch { completion(.failure(error)) }
        }
    }

    func getDPCC(_ pcode: UInt16) -> Param? {
        for i in 0..<dpParams.count {
            if dpParams[i].pcode == pcode {
                return dpParams[i]
            }
        }

        for i in 0..<ccParams.count {
            if ccParams[i].pcode == pcode {
                return ccParams[i]
            }
        }
        return nil
    }

    func setDPCC(_ pcode: UInt16, _ val: Int64) -> Bool {
		guard let param = getDPCC(pcode) else { return false }

		var outdata: Data
	    switch param.datatype {
	    case .INT8, .UINT8:
	        let v = UInt8(truncatingIfNeeded: val)
	        outdata = Data([v])

	    case .INT16, .UINT16:
	        let v = UInt16(truncatingIfNeeded: val).littleEndian
	        outdata = withUnsafeBytes(of: v) { Data($0) }

	    case .INT32, .UINT32:
	        let v = UInt32(truncatingIfNeeded: val).littleEndian
	        outdata = withUnsafeBytes(of: v) { Data($0) }

	    case .INT64, .UINT64:
	        let v = UInt64(truncatingIfNeeded: val).littleEndian
	        outdata = withUnsafeBytes(of: v) { Data($0) }

		default:
			return false
	    }

		if !param.cc_dp {	// DP
			if param.modeRW != .RW { return false }
            sendCommand(opCode: PTP_OC.SDIO_SetExtDevicePropValue, params: [UInt32(pcode),1], outData: outdata) { result, inData in
                guard result else { return }
        	}
		} else {			// CC
            sendCommand(opCode: PTP_OC.SDIO_ControlDevice, params: [UInt32(pcode),1], outData: outdata) { result, inData in
                guard result else { return }
        	}
		}
        return true
    }

    func setDP(_ pcode: UInt16, _ type: TypeIncDec) {
		guard let param = getDPCC(pcode) else { return }
		if param.cc_dp { return }

		var val: Int64
		switch param.formflag {
		case .Range:
			if param.enums.count != 3 { return }

			val = param.current
			switch type {
			case .Inc:
				if val >= param.enums[1] { return }
				val += param.enums[2]
			case .Dec:
				if val <= param.enums[0] { return }
				val -= param.enums[2]
			case .Max:
				val = param.enums[1]
			case .Min:
				val = param.enums[0]
			}

		case .Enum:
			var index = param.currentIndex
			switch type {
			case .Inc:
				if index >= param.enums.count-1 { return }
				index += 1
			case .Dec:
				if index <= 0 { return }
				index -= 1
			case .Max:
				index = param.enums.count-1
			case .Min:
				index = 0
			}
			val = param.enums[index]

		default:
			return
		}
		_ = setDPCC(pcode, val)
	}

    func setCC(_ pcode: UInt16, _ val: Int64) {
		_ = setDPCC(pcode, val)
	}

	func listcc() {
		log("listcc")
        for i in 0..<ccList.count/2 {
			let cc_enum = PTP_CC(rawValue: PTPParser.readUInt16LE(ccList, offset: i*2)) ?? .UNDEF
			if cc_enum != PTP_CC.UNDEF {
                log(String(format: "  %04X:", cc_enum.rawValue) + String(describing: cc_enum))
			}
        }
	}

	func setupCamera(_ completion: ((Bool) -> Void)?) {
		log("setupCamera")
    	setDP_wait(DPC.Position_Key_Setting.rawValue, 1) { [weak self] result in
			if result { self?.log("  D25A:Position_Key_Setting=1(PC remote)") }

            self?.setDP_wait(DPC.Still_Image_Save_Destination.rawValue, 0x11/*PC+camera*/) { [weak self] result in
			if result { self?.log("  D222:Still_Image_Save_Destination=0x11(PC+camera)") }

		    	self?.setDP_wait(DPC.USB_Power_Supply.rawValue, 1/*off*/) { [weak self] result in
					if result { self?.log("  D150:USB_Power_Supply=1(off)") }

					completion?(true)
				}
			}
    	}
	}

	func capture(_ completion: ((Bool) -> Void)?) {
		if PTPOperation_cb != nil { completion?(false); return }

	    let capture_cb = { [weak self] result in	// didReceivePTPEvent
	        guard let self else { completion?(false); return }
			guard result else { completion?(false); return }

			// 2. S2=2, S2=1, S1=1
			guard self.setDPCC(PTP_CC.S2_Button.rawValue, 2) else { completion?(false); return }
			DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(30)) {
				guard self.setDPCC(PTP_CC.S2_Button.rawValue, 1) else { completion?(false); return }
				guard self.setDPCC(PTP_CC.S1_Button.rawValue, 1) else { completion?(false); return }
		        completion?(true)
			}
	    }

		log("capture")
		// 1. S1=2 (3sec timeout)
		guard let param = getDPCC(DPC.Focus_Mode.rawValue) else { completion?(false); return }
		if param.current == 0x0001 {	// manual focus
			let result = setDPCC(PTP_CC.S1_Button.rawValue, 2)
			guard result else { completion?(false); return }
			capture_cb(true)
		} else {
	        PTPOperation_timeout?.cancel()
	        PTPOperation_timeout = nil

	        PTPOperation_dp = DPC.Focus_Indication
	        PTPOperation_cb = capture_cb

	        let timeout = DispatchWorkItem { [weak self] in
	            guard let self else { completion?(false); return }
	            guard self.PTPOperation_cb != nil else { completion?(false); return }

	            self.log("  setDP timeout")
                guard self.setDPCC(PTP_CC.S1_Button.rawValue, 1) else { completion?(false); return }
	            self.finishPTPOperation(false)
	        }

	        PTPOperation_timeout = timeout
	        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: timeout)
			let result = setDPCC(PTP_CC.S1_Button.rawValue, 2)
			guard result else { finishPTPOperation(false); return }
		}
	}

	func liveview(completion: ((Bool, Data?) -> Void)?) {
        sendCommand(opCode: PTP_OC.GetObject, params: [0xFFFFC002], outData: nil) { result, inData in		// liveview
            guard result else {
            	completion?(false, nil)
                return
            }
            guard let inData else {
            	completion?(false, nil)
                return
            }
            if inData.count < 16 {
            	completion?(false, nil)
                return
            }
			let lv_offset   = Int(PTPParser.readUInt32LE(inData, offset: 0))
			let lv_size     = Int(PTPParser.readUInt32LE(inData, offset: 4))
			//let prop_offset = Int(PTPParser.readUInt32LE(inData, offset: 8))
			//let prop_size   = Int(PTPParser.readUInt32LE(inData, offset: 12))
			if lv_offset+lv_size > inData.count {
            	completion?(false, nil)
                return
            }

            let lvData = inData.subdata(in: lv_offset ..< (lv_offset+lv_size))
            completion?(true, lvData)
            return
    	}
        return
	}

    private func setDP_wait(_ pcode: UInt16, _ val: Int64, completion: ((Bool) -> Void)?) {
		guard let param = getDPCC(pcode) else { completion?(false); return }
		if val == param.current { completion?(true); return }
        let dp_enum = DPC(rawValue: pcode) ?? .UNDEF
		if PTPOperation_cb != nil { completion?(false); return }

        //log(String(format: "SetDP:%04X:%@=%d", Int(pcode), String(describing: dp_enum), val))
        PTPOperation_timeout?.cancel()
        PTPOperation_timeout = nil
        PTPOperation_dp = dp_enum
        PTPOperation_cb = completion  // didReceivePTPEvent

        let timeout = DispatchWorkItem { [weak self] in
            guard let self else { completion?(false); return }
            guard self.PTPOperation_cb != nil else { completion?(false); return }

            self.log("  setDP timeout")
            self.finishPTPOperation(false)
        }
        PTPOperation_timeout = timeout

        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: timeout)

		let result = setDPCC(pcode, val)
		guard result else { finishPTPOperation(false); return }
    }

    private func getVariableVal(_ datatype: PTP_DT, _ data: Data, _ dp: inout Int) -> Int64 {
        var val: Int64 = 0

        switch datatype {
        case .INT8:
            if dp < data.count {
                val = Int64(Int8(bitPattern: data[dp]))
                dp += 1
            }

        case .UINT8:
            if dp < data.count {
                val = Int64(data[dp])
                dp += 1
            }

        case .INT16:
            if dp + 1 < data.count {
                val = Int64(Int16(bitPattern: PTPParser.readUInt16LE(data, offset: dp)))
                dp += 2
            }

        case .UINT16:
            if dp + 1 < data.count {
                val = Int64(PTPParser.readUInt16LE(data, offset: dp))
                dp += 2
            }

        case .INT32:
            if dp + 3 < data.count {
                val = Int64(Int32(bitPattern: PTPParser.readUInt32LE(data, offset: dp)))
                dp += 4
            }

        case .UINT32:
            if dp + 3 < data.count {
                val = Int64(PTPParser.readUInt32LE(data, offset: dp))
                dp += 4
            }

        case .INT64:
            if dp + 7 < data.count {
                let u64 = PTPParser.readUInt64LE(data, offset: dp)
                val = Int64(bitPattern: u64)
                dp += 8
            }

        case .UINT64:
            if dp + 7 < data.count {
                let u64 = PTPParser.readUInt64LE(data, offset: dp)
                val = Int64(bitPattern: u64)
                dp += 8
            }

        case .STR:
            if dp < data.count {
                let strLen = Int(data[dp])
                dp += 1
                dp += strLen * 2
            }

        default:
            log("unknown datatype")
        }

        return val
    }

    private func updateStatus(_ text: String) {
        cameraStatus = text
        onStatusChanged?(text)
    }

    private func updateCameraName(_ text: String) {
        onCameraNameChanged?(text)
    }

    fileprivate func log(_ text: String) {
        onLog?(text)
    }

    fileprivate func handlePTPEvent(_ eventData: Data) {
        do {
            let parsed = try PTPParser.parseContainer(eventData)
            guard let event_enum = PTP_SDIE(rawValue: parsed.code) else { return }
            log("e-\(hex16(parsed.code)):\(String(describing: event_enum)) [\(parsed.params.map {String($0)}.joined(separator: ","))]")
            if parsed.code == PTP_SDIE.DevicePropChanged.rawValue {
                getAllDP()
            }
            if parsed.code == PTP_SDIE.CapturedEvent.rawValue { onCaptureDetected?() }
            if parsed.code == PTP_SDIE.ObjectAdded.rawValue { getAllDP(onlyDiff: false) }
        } catch {
            log("PTP EVENT PARSE ERROR: \(error)")
        }
    }

    fileprivate func hex16(_ value: UInt16) -> String {
        String(format: "%04X", value)
    }

    fileprivate func hex32(_ value: UInt32) -> String {
        String(format: "%08X", value)
    }
}

extension CameraManager: ICDeviceBrowserDelegate {

    func deviceBrowser(_ browser: ICDeviceBrowser, didAdd device: ICDevice, moreComing: Bool) {
        log("didAdd device: \(device.name ?? "unknown")")

        guard let cam = device as? ICCameraDevice else {
            log("device is not ICCameraDevice")
            return
        }

        camera = cam
        cam.delegate = self

        updateCameraName(cam.name ?? "unknown")
        updateStatus("disconnected")

        log("camera assigned: \(cam.name ?? "unknown")")

        if !moreComing {
            log("device enumeration completed")
        }
    }

    func deviceBrowser(_ browser: ICDeviceBrowser, didRemove device: ICDevice, moreGoing: Bool) {
        log("didRemove device: \(device.name ?? "unknown")")

        if let cam = device as? ICCameraDevice, cam == camera {
            cancelCommandQueue()
            camera = nil
            updateCameraName("(none)")
            updateStatus("camera removed")
        }
    }
}

extension CameraManager: ICDeviceDelegate, ICCameraDeviceDelegate {

    // ICDeviceDelegate

    func device(_ device: ICDevice, didOpenSessionWithError error: (any Error)?) {
        if let error {
            log("didOpenSessionWithError: \(error.localizedDescription)")
            updateStatus("open failed")
            finishPTPOperation(false)
            return
        }

        log("session opened: \(device.name ?? "unknown")")
        finishPTPOperation(true)
    }

    func device(_ device: ICDevice, didCloseSessionWithError error: (any Error)?) {
        if let error {
            log("didCloseSessionWithError: \(error.localizedDescription)")
        } else {
            log("session closed")
        }
        finishPTPOperation(true)
        camera?.delegate = nil
    }

    func device(_ device: ICDevice, didEncounterError error: (any Error)?) {
        if let error {
            log("device error: \(error.localizedDescription)")
            cancelCommandQueue()
            updateStatus("device error")
        }
    }

    func didRemove(_ device: ICDevice) {
        log("removed")
        disconnectSequence() { result in
            return
        }
    }

    func cameraDeviceDidRemoveAccessRestriction(_ device: ICDevice) {
        log("cameraDeviceDidRemoveAccessRestriction")
    }

    func cameraDeviceDidEnableAccessRestriction(_ device: ICDevice) {
        log("cameraDeviceDidEnableAccessRestriction")
    }

    func deviceDidBecomeReady(withCompleteContentCatalog device: ICCameraDevice) {
        //
    }


    // ICCameraDeviceDelegate

    func cameraDevice(_ camera: ICCameraDevice, didAdd items: [ICCameraItem]) {
        log("cameraDevice didAdd items: \(items.count)")
    }

    func cameraDevice(_ camera: ICCameraDevice, didRemove items: [ICCameraItem]) {
        log("cameraDevice didRemove items: \(items.count)")
    }

    func cameraDevice(_ camera: ICCameraDevice, didRenameItems items: [ICCameraItem]) {
        log("cameraDevice didRenameItems: \(items.count)")
    }

    func cameraDeviceDidChangeCapability(_ camera: ICCameraDevice) {
        log("cameraDeviceDidChangeCapability")
    }

    func cameraDevice(_ camera: ICCameraDevice,
                      didReceiveThumbnail thumbnail: CGImage?,
                      for item: ICCameraItem,
                      error: (any Error)?) {
        if let error {
            log("didReceiveThumbnail error: \(error.localizedDescription)")
        } else {
            log("didReceiveThumbnail for item: \(item.name ?? "unknown")")
        }
    }

    func cameraDevice(_ camera: ICCameraDevice,
                      didReceiveMetadata metadata: [AnyHashable : Any]?,
                      for item: ICCameraItem,
                      error: (any Error)?) {
        if let error {
            log("didReceiveMetadata error: \(error.localizedDescription)")
        } else {
            log("didReceiveMetadata for item: \(item.name ?? "unknown")")
        }
    }

    func cameraDevice(_ camera: ICCameraDevice, didReceivePTPEvent eventData: Data) {
        //log("PTP EVENT RAW \(eventData.hexDump())")
        handlePTPEvent(eventData)
    }
}


@MainActor extension CameraManager: SonyPhotoSetupTransport {
    func readPhotoSetupProperties() async throws -> [SonyPropertyRecord] {
        try await withCheckedThrowingContinuation { continuation in
            getAllDP(onlyDiff: false) { ok in
                if ok { continuation.resume(returning: Array(self.photoPropertyRecords.values)) }
                else { continuation.resume(throwing: PhotoPipelineError.message("读取相机参数失败；" + self.lastCommandFailure)) }
            }
        }
    }

    func writePhotoSetupProperty(_ property: SonyPropertyRecord, value: Int64) async throws {
        let size: Int
        switch property.type {
        case 1, 2: size = 1
        case 3, 4: size = 2
        case 5, 6: size = 4
        case 7, 8: size = 8
        default: throw PhotoPipelineError.message("传输参数类型不支持：" + String(format: "%04X", property.type))
        }
        let data = Data((0..<size).map { UInt8(truncatingIfNeeded: UInt64(bitPattern: value) >> ($0 * 8)) })
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            sendCommand(opCode: .SDIO_SetExtDevicePropValue, params: [UInt32(property.code)], outData: data) { ok, _ in
                if ok { continuation.resume() }
                else { continuation.resume(throwing: PhotoPipelineError.message(self.lastCommandFailure.isEmpty ? "相机拒绝写入传输参数" : self.lastCommandFailure)) }
            }
        }
    }
}
