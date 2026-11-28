import Foundation
import UIKit
import Photos
import CryptoKit

extension CameraViewModel {
    var monitorFilterTitle: String {
        filterSettings.preset == .custom ? (importedLUT?.title ?? filterSettings.preset.title) : filterSettings.preset.title
    }
    var isOriginalZVE10: Bool {
        let name = cameraName.uppercased().filter { $0.isLetter || $0.isNumber }
        return name == "ZVE10" || name == "SONYZVE10"
    }
    var isPhotoBusy: Bool { isConfiguringPhotos || isCapturingPhoto || isReceivingPhoto || isProcessingPhoto || isReadingImport }
    var canCapture: Bool {
        cameraStatus == "connected" && isLiveview && isPreviewCurrent && !isPhotoBusy && !isWaitingForPhoto
            && (!automaticallyReceivePhotos || photoReceptionReady)
    }
    var currentRecipe: FilterRecipe {
        FilterRecipe(settings: filterSettings,
                     lut: filterSettings.preset == .custom ? importedLUT : bundledLUTs[filterSettings.preset])
    }
    func isFilterAvailable(_ preset: FilterPreset) -> Bool {
        if preset == .custom { return importedLUT != nil }
        return preset.bundledFilename == nil || bundledLUTs[preset] != nil
    }
    var isLatestPhotoSaved: Bool {
        guard let photo = latestPhoto else { return false }
        return photoSaveTracker.isSaved(PhotoSaveTracker.identifier(for: photo.filteredURL))
    }
    var isSavingLatestPhoto: Bool {
        guard let photo = latestPhoto else { return false }
        return photoSaveTracker.isSaving(PhotoSaveTracker.identifier(for: photo.filteredURL))
    }

    func resetPreviewSession() {
        photoWaitTask?.cancel()
        photoWaitTask = nil
        pendingCaptureLook = nil
        displayedLook = nil
        isWaitingForPhoto = false
        isPreviewCurrent = false
        usesManualPhotoReception = false
        photoReceptionDiagnostics = ""
        cameraTelemetry = CameraTelemetry()
        isLiveview = false
        jpegData = Data()
        previewImage = nil
        filterThumbnails = [:]
        lastThumbnailsAt = .distantPast
    }

    func snapshotDisplayedLook() -> CaptureLook {
        CaptureLook(recipe: displayedLook?.recipe ?? currentRecipe,
                    referenceFrame: displayedLook?.referenceFrame, capturedAt: Date(),
                    resolutionRequirement: isOriginalZVE10 ? manager.currentZVE10ResolutionRequirement() : nil)
    }

    func renderCurrentPreview() {
        guard !jpegData.isEmpty, !isRenderingPreview, !isProcessingPhoto, isFilterAvailable(filterSettings.preset) else { return }
        let revision = previewRevision, data = jpegData, connection = connectionID
        let recipe = currentRecipe
        isRenderingPreview = true
        Task {
            defer {
                isRenderingPreview = false
                if previewRevision != revision { renderCurrentPreview() }
            }
            do {
                let frame = try await imageProcessor.renderPreview(data, settings: recipe.settings, lut: recipe.lut)
                guard previewRevision == revision, connectionID == connection else { return }
                displayedLook = CaptureLook(recipe: recipe, referenceFrame: frame)
                previewImage = UIImage(cgImage: frame.image)
                isPreviewCurrent = true
                lastPreviewError = nil
                refreshFilterThumbnails()
            } catch {
                if lastPreviewError != error.localizedDescription {
                    lastPreviewError = error.localizedDescription
                    outputLog("滤镜预览：\(error.localizedDescription)")
                    photoError = error.localizedDescription
                }
            }
        }
    }

    func refreshFilterThumbnails() {
        guard !jpegData.isEmpty, !isRenderingThumbnails, !isProcessingPhoto, !isReceivingPhoto,
              Date().timeIntervalSince(lastThumbnailsAt) >= 0.8 else { return }
        isRenderingThumbnails = true
        lastThumbnailsAt = Date()
        let data = jpegData, recipe = currentRecipe, revision = previewRevision, connection = connectionID
        let customLUT = importedLUT, library = bundledLUTs
        Task {
            defer { isRenderingThumbnails = false }
            do {
                let images = try await imageProcessor.filterThumbnails(data, settings: recipe.settings, lut: customLUT,
                                                                       bundledLUTs: library)
                guard revision == previewRevision, connectionID == connection else { return }
                filterThumbnails = images.mapValues { UIImage(cgImage: $0.image) }
            } catch { outputLog("滤镜缩略图：\(error.localizedDescription)") }
        }
    }

    func startPhotoMonitoring() {
        photoTimer?.invalidate()
        photoTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self, self.cameraStatus == "connected", !self.isPhotoBusy else { return }
            self.manager.getAllDP(onlyDiff: false)
        }
        if automaticallyReceivePhotos { preparePhotoReception() }
        else { manager.getAllDP(onlyDiff: false) }
    }

    func preparePhotoReception() {
        guard cameraStatus == "connected", !isPhotoBusy, !isWaitingForPhoto else { return }
        let connection = connectionID
        photoReceptionReady = false
        usesManualPhotoReception = false
        photoError = nil
        isConfiguringPhotos = true
        photoStatus = "正在设置原始尺寸、仅 JPEG、PC+相机…"
        manager.prepareOriginalPhotoReception { [weak self] ready, message in
            guard let self, self.connectionID == connection else { return }
            self.isConfiguringPhotos = false
            self.photoReceptionReady = ready
            self.photoReceptionDiagnostics = "相机：\(self.cameraName)\n" + self.manager.photoReceptionDiagnostics
            self.photoStatus = message
            self.outputLog(message)
        }
    }

    func useCurrentCameraSettingsForTrial() {
        guard isOriginalZVE10, cameraStatus == "connected", !isPhotoBusy, !isWaitingForPhoto,
              automaticallyReceivePhotos else { return }
        usesManualPhotoReception = true
        photoReceptionReady = true
        photoError = nil
        photoStatus = "校验试拍：使用相机现有设置，收到 JPEG 后核对原尺寸"
        photoReceptionDiagnostics = "相机：\(cameraName)\n手动校验试拍（未将未知参数标记为已确认）\n" + manager.photoReceptionDiagnostics
        outputLog(photoReceptionDiagnostics)
        manager.getAllDP(onlyDiff: false)
    }

    func captureFilteredPhoto() {
        guard canCapture else { return }
        let connection = connectionID, look = snapshotDisplayedLook()
        photoError = nil
        pendingCaptureLook = look
        isCapturingPhoto = true
        photoStatus = "正在拍摄 · \(look.recipe.settings.preset.title)"
        manager.capture { [weak self] success in
            guard let self, self.connectionID == connection else { return }
            self.isCapturingPhoto = false
            if success {
                if self.automaticallyReceivePhotos && self.photoReceptionReady {
                    self.isWaitingForPhoto = true
                    self.photoStatus = "等待相机原图 · 已锁定拍摄时滤镜"
                    self.startPhotoWaitTimeout(for: look.id)
                } else { self.photoStatus = "已触发快门，照片保存在相机" }
                self.manager.getAllDP(onlyDiff: false)
            } else {
                self.pendingCaptureLook = nil
                self.photoError = "未能触发快门，请确认相机处于照片模式；也可按相机快门后自动接收"
            }
        }
    }

    private func startPhotoWaitTimeout(for id: UUID) {
        photoWaitTask?.cancel()
        photoWaitTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(90)) } catch { return }
            guard let self, self.isWaitingForPhoto, self.pendingCaptureLook?.id == id else { return }
            self.isWaitingForPhoto = false
            self.pendingCaptureLook = nil
            self.photoStatus = "未收到相机照片，请检查电脑遥控的保存和传输设置"
            self.photoError = self.photoStatus
        }
    }

    func receiveQueuedPhoto() {
        guard cameraStatus == "connected", automaticallyReceivePhotos, photoReceptionReady, !isPhotoBusy else { return }
        photoError = nil
        let look = pendingCaptureLook ?? snapshotDisplayedLook()
        pendingCaptureLook = nil
        photoWaitTask?.cancel()
        photoWaitTask = nil
        isWaitingForPhoto = false
        let connection = connectionID
        isReceivingPhoto = true
        photoStatus = "正在接收原尺寸 JPEG…"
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
                guard !self.recentPhotoIDs.contains(identity) else {
                    self.photoStatus = "已跳过相机重复返回的照片"
                    return
                }
                self.recentPhotoIDs.append(identity)
                if self.recentPhotoIDs.count > 32 { self.recentPhotoIDs.removeFirst() }
                self.processOriginal(data, filename: info.filename, look: look,
                                     expectedWidth: info.width, expectedHeight: info.height)
            }
        }
    }

    private func processOriginal(_ data: Data, filename: String, look: CaptureLook,
                                 expectedWidth: Int = 0, expectedHeight: Int = 0, existingOriginal: URL? = nil) {
        isProcessingPhoto = true
        photoStatus = "正在按拍摄时效果处理原尺寸照片…"
        let saveToLibrary = automaticallySaveToPhotos
        Task {
            defer { isProcessingPhoto = false; renderCurrentPreview() }
            do {
                let photo = try await imageProcessor.processPhoto(data, filename: filename, look: look,
                                                                  expectedWidth: expectedWidth, expectedHeight: expectedHeight,
                                                                  existingOriginal: existingOriginal)
                let frame = await imageProcessor.thumbnail(photo.filteredURL)
                latestPhotoPreview = frame.map { UIImage(cgImage: $0.image) }
                // Publish the photo only after its own thumbnail is ready.
                latestPhoto = photo
                photoStatus = "已导出 \(photo.width) × \(photo.height) · \(photo.filterTitle)"
                outputLog(photoStatus + " → " + photo.filteredURL.lastPathComponent)
                if saveToLibrary {
                    if try await saveToPhotoLibrary(photo.filteredURL) { photoStatus = "已自动保存到相册 · \(photo.filterTitle)" }
                } else { photoStatus += " · 已保存到文件" }
            } catch {
                photoStatus = error.localizedDescription
                photoError = error.localizedDescription
                outputLog(error.localizedDescription)
            }
        }
    }

    func reprocessLatestPhoto() {
        guard !isPhotoBusy, let photo = latestPhoto else { return }
        let look = CaptureLook(recipe: currentRecipe)
        isReadingImport = true
        Task {
            defer { isReadingImport = false }
            do {
                let (data, _) = try await imageProcessor.readImportFile(photo.originalURL, limit: 128 * 1024 * 1024)
                processOriginal(data, filename: photo.originalURL.lastPathComponent, look: look, existingOriginal: photo.originalURL)
            } catch { photoError = error.localizedDescription }
        }
    }

    func importFile(_ url: URL, isLUT: Bool) {
        guard !isPhotoBusy else { return }
        let importLook = CaptureLook(recipe: currentRecipe)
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
                    lastThumbnailsAt = .distantPast
                    photoStatus = "已载入 LUT：\(importedLUT?.title ?? filename)"
                } else { processOriginal(bytes, filename: filename, look: importLook) }
            } catch { photoError = error.localizedDescription }
        }
    }

    func refreshSavePermission() {
        let status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
        libraryPermissionDenied = status == .denied || status == .restricted
    }

    func openPhotoPermissionSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    func saveLatestPhotoToLibrary() {
        guard let photo = latestPhoto else { return }
        Task {
            do {
                if try await saveToPhotoLibrary(photo.filteredURL) { photoStatus = "已保存滤镜照片到系统相册" }
            } catch { photoError = error.localizedDescription }
        }
    }

    private func saveToPhotoLibrary(_ url: URL) async throws -> Bool {
        let key = PhotoSaveTracker.identifier(for: url)
        if photoSaveTracker.isSaved(key) { return true }
        guard photoSaveTracker.begin(key) else { return false }
        do {
            var status = PHPhotoLibrary.authorizationStatus(for: .addOnly)
            if status == .notDetermined { status = await PHPhotoLibrary.requestAuthorization(for: .addOnly) }
            refreshSavePermission()
            guard status == .authorized || status == .limited else {
                throw PhotoPipelineError.message("相册未授权，照片已保存在文件中；可开启相册权限后重试保存")
            }
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetCreationRequest.forAsset().addResource(with: .photo, fileURL: url, options: nil)
            }
            photoSaveTracker.finish(key, succeeded: true)
            UserDefaults.standard.set(photoSaveTracker.savedIdentifiers, forKey: "savedPhotoExportIDs")
            return true
        } catch {
            photoSaveTracker.finish(key, succeeded: false)
            throw error
        }
    }
}
