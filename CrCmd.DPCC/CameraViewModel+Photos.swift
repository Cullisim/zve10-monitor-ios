import Foundation
import UIKit
import Photos
import CryptoKit

extension CameraViewModel {
    var isPhotoBusy: Bool { isConfiguringPhotos || isCapturingPhoto || isReceivingPhoto || isProcessingPhoto || isReadingImport }

    func renderCurrentPreview() {
        guard !jpegData.isEmpty, !isRenderingPreview, !isProcessingPhoto else { return }
        let revision = previewRevision, data = jpegData
        let settings = filterSettings, lut = importedLUT
        isRenderingPreview = true
        Task {
            defer {
                isRenderingPreview = false
                if previewRevision != revision { renderCurrentPreview() }
            }
            do {
                let frame = try await imageProcessor.renderPreview(data, settings: settings, lut: lut)
                guard previewRevision == revision else { return }
                previewImage = UIImage(cgImage: frame.image)
                lastPreviewError = nil
            } catch {
                if lastPreviewError != error.localizedDescription {
                    lastPreviewError = error.localizedDescription
                    outputLog("滤镜预览：\(error.localizedDescription)")
                    photoError = error.localizedDescription
                }
            }
        }
    }

    func startPhotoMonitoring() {
        photoTimer?.invalidate()
        photoTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, self.cameraStatus == "connected", self.automaticallyReceivePhotos, !self.isPhotoBusy else { return }
            self.manager.getAllDP(onlyDiff: false)
        }
        if automaticallyReceivePhotos { preparePhotoReception() }
        else { manager.getAllDP(onlyDiff: false) }
    }

    func preparePhotoReception() {
        guard cameraStatus == "connected", !isPhotoBusy else { return }
        let connection = connectionID
        photoReceptionReady = false
        isConfiguringPhotos = true
        photoStatus = "正在设置原始尺寸、仅 JPEG、PC+相机…"
        manager.prepareOriginalPhotoReception { [weak self] ready, message in
            guard let self, self.connectionID == connection else { return }
            self.isConfiguringPhotos = false
            self.photoReceptionReady = ready
            self.photoStatus = message
            self.outputLog(message)
        }
    }

    func captureFilteredPhoto() {
        guard cameraStatus == "connected", !isPhotoBusy else { return }
        let connection = connectionID
        pendingCaptureSettings = filterSettings
        pendingCaptureLUT = importedLUT
        isCapturingPhoto = true
        photoStatus = "正在对焦拍照…"
        manager.capture { [weak self] success in
            guard let self, self.connectionID == connection else { return }
            self.isCapturingPhoto = false
            if success {
                self.photoStatus = self.automaticallyReceivePhotos && self.photoReceptionReady ? "已触发快门，等待相机原图…" : "已触发快门，请检查相机保存与接收设置"
                self.manager.getAllDP(onlyDiff: false)
            } else {
                self.pendingCaptureSettings = nil
                self.pendingCaptureLUT = nil
                self.photoError = "未能触发快门，请确认相机处于照片模式；也可按相机快门后自动接收"
            }
        }
    }

    func receiveQueuedPhoto() {
        guard cameraStatus == "connected", automaticallyReceivePhotos, photoReceptionReady, !isPhotoBusy else { return }
        let settings = pendingCaptureSettings ?? filterSettings
        let lut = pendingCaptureSettings == nil ? importedLUT : pendingCaptureLUT
        pendingCaptureSettings = nil
        pendingCaptureLUT = nil
        let connection = connectionID
        isReceivingPhoto = true
        photoStatus = "正在接收相机原图，取景会短暂停顿…"
        manager.downloadQueuedPhoto { [weak self] result in
            guard let self else { return }
            self.isReceivingPhoto = false
            switch result {
            case .failure(let error):
                guard self.connectionID == connection else { return }
                self.photoStatus = error.localizedDescription
                self.outputLog(error.localizedDescription)
            case .success(let (data, info)):
                let identity = info.filename + SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                guard !self.recentPhotoIDs.contains(identity) else { return }
                self.recentPhotoIDs.append(identity)
                if self.recentPhotoIDs.count > 32 { self.recentPhotoIDs.removeFirst() }
                self.processOriginal(data, filename: info.filename, settings: settings, lut: lut,
                                     expectedWidth: info.width, expectedHeight: info.height)
            }
        }
    }

    private func processOriginal(_ data: Data, filename: String, settings: FilterSettings, lut: CubeLUT?,
                                 expectedWidth: Int = 0, expectedHeight: Int = 0, existingOriginal: URL? = nil) {
        isProcessingPhoto = true
        photoStatus = "已接收，正在处理并导出原尺寸照片…"
        let saveToLibrary = automaticallySaveToPhotos
        Task {
            defer { isProcessingPhoto = false; renderCurrentPreview() }
            do {
                let photo = try await imageProcessor.processPhoto(data, filename: filename, settings: settings, lut: lut,
                                                                  expectedWidth: expectedWidth, expectedHeight: expectedHeight,
                                                                  existingOriginal: existingOriginal)
                latestPhoto = photo
                if let frame = await imageProcessor.thumbnail(photo.filteredURL) {
                    latestPhotoPreview = UIImage(cgImage: frame.image)
                }
                photoStatus = "已导出 \(photo.width) × \(photo.height) · \(photo.filterTitle)"
                outputLog(photoStatus + " → " + photo.filteredURL.lastPathComponent)
                if saveToLibrary { try await saveToPhotoLibrary(photo.filteredURL); photoStatus += " · 已保存相册" }
            } catch {
                photoStatus = error.localizedDescription
                photoError = error.localizedDescription
                outputLog(error.localizedDescription)
            }
        }
    }

    func reprocessLatestPhoto() {
        guard !isPhotoBusy, let photo = latestPhoto else { return }
        let settings = filterSettings, lut = importedLUT
        isReadingImport = true
        Task {
            defer { isReadingImport = false }
            do {
                let (data, _) = try await imageProcessor.readImportFile(photo.originalURL, limit: 128 * 1024 * 1024)
                processOriginal(data, filename: photo.originalURL.lastPathComponent, settings: settings, lut: lut,
                                existingOriginal: photo.originalURL)
            } catch { photoError = error.localizedDescription }
        }
    }

    func importFile(_ url: URL, isLUT: Bool) {
        guard !isPhotoBusy else { return }
        isReadingImport = true
        Task {
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
                isReadingImport = false
            }
            do {
                let limit = isLUT ? 20 * 1024 * 1024 : 128 * 1024 * 1024
                let (bytes, filename) = try await imageProcessor.readImportFile(url, limit: limit)
                if isLUT {
                    importedLUT = try await imageProcessor.importLUT(data: bytes, filename: filename)
                    filterSettings.preset = .custom
                    photoStatus = "已载入 LUT：\(importedLUT?.title ?? filename)"
                } else {
                    processOriginal(bytes, filename: filename, settings: filterSettings, lut: importedLUT)
                }
            } catch { photoError = error.localizedDescription }
        }
    }

    func saveLatestPhotoToLibrary() {
        guard let photo = latestPhoto else { return }
        Task {
            do { try await saveToPhotoLibrary(photo.filteredURL); photoStatus = "已保存滤镜照片到系统相册" }
            catch { photoError = error.localizedDescription }
        }
    }

    private func saveToPhotoLibrary(_ url: URL) async throws {
        var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .addOnly) }
        guard status == .authorized || status == .limited else {
            throw PhotoPipelineError.message("照片已导出到 App 文稿；请在系统设置允许添加照片，或用分享按钮导出")
        }
        try await PHPhotoLibrary.shared().performChanges {
            PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: url, options: nil)
        }
    }
}
