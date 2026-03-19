import SwiftUI
import PhotosUI
import AVFoundation
import Photos

@Observable
@MainActor
class ConversionViewModel {
    // Selection
    var selectedItem: PhotosPickerItem?
    var qualityLevel: QualityLevel = .high

    // Video state
    var videoURL: URL?
    var videoDuration: Double = 0
    var trimStart: Double = 0
    var trimEnd: Double = 3.0

    // Key frame selection (0.0–1.0, position within selected range)
    var keyFramePosition: Double = 0.5

    // Thumbnails for trimmer
    var thumbnails: [UIImage] = []

    // UI state
    var isLoading = false
    var isConverting = false
    var showTrimmer = false
    var showSuccess = false
    var errorMessage: String?
    var loadProgress: Double = 0
    var convertProgress: Double = 0

    // Preview result
    var resultImageURL: URL?
    var resultVideoURL: URL?

    // Key frame debounce
    private var keyFrameTask: Task<Void, Never>?
    var keyFrameThumb: UIImage?

    var canConvert: Bool {
        videoURL != nil && !isConverting && !isLoading
    }

    var selectedDuration: Double {
        trimEnd - trimStart
    }

    /// Absolute time of key frame within the video
    var keyFrameTime: Double {
        trimStart + (trimEnd - trimStart) * keyFramePosition
    }

    // MARK: - Video Loading

    func onVideoSelected() async {
        guard let item = selectedItem else { return }
        isLoading = true
        loadProgress = 0
        errorMessage = nil

        do {
            loadProgress = 0.1
            guard let video = try await item.loadTransferable(type: VideoFile.self) else {
                errorMessage = String(localized: "error.loadFailed")
                isLoading = false
                return
            }

            loadProgress = 0.4
            videoURL = video.url
            let asset = AVURLAsset(url: video.url)
            let duration = try await asset.load(.duration)
            videoDuration = CMTimeGetSeconds(duration)

            loadProgress = 0.5

            trimStart = 0
            trimEnd = min(3.0, videoDuration)
            keyFramePosition = 0.5
            await generateThumbnails(from: asset)
            showTrimmer = true

            // Generate initial key frame thumbnail
            await updateKeyFrameThumb()

            loadProgress = 1.0
        } catch {
            errorMessage = error.localizedDescription
        }

        isLoading = false
    }

    // MARK: - Conversion

    func convert() async {
        guard let videoURL else { return }
        isConverting = true
        convertProgress = 0
        errorMessage = nil

        do {
            let result = try await LivePhotoService.convert(
                videoURL: videoURL,
                startTime: trimStart,
                endTime: trimEnd,
                quality: qualityLevel,
                stillImageTimeOffset: keyFramePosition,
                onProgress: { progress in
                    self.convertProgress = progress
                }
            )

            convertProgress = 0.95

            try await LivePhotoService.saveToPhotoLibrary(
                imageURL: result.imageURL,
                videoURL: result.videoURL
            )

            convertProgress = 1.0
            resultImageURL = result.imageURL
            resultVideoURL = result.videoURL
            showSuccess = true
        } catch {
            errorMessage = error.localizedDescription
        }

        isConverting = false
    }

    // MARK: - Thumbnails

    func generateThumbnails(from asset: AVAsset) async {
        nonisolated(unsafe) let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 200, height: 200)

        let count = 15
        let interval = videoDuration / Double(count)
        var images: [UIImage] = []

        for i in 0..<count {
            let time = CMTime(seconds: interval * Double(i), preferredTimescale: 600)
            if let cgImage = try? await generator.image(at: time).image {
                images.append(UIImage(cgImage: cgImage))
            }
            // Progress: 0.5 → 1.0 during thumbnail generation
            loadProgress = 0.5 + 0.5 * (Double(i + 1) / Double(count))
        }

        thumbnails = images
    }

    // MARK: - Key Frame Thumbnail (debounced)

    func requestKeyFrameUpdate() {
        keyFrameTask?.cancel()
        keyFrameTask = Task {
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            await updateKeyFrameThumb()
        }
    }

    private func updateKeyFrameThumb() async {
        guard let videoURL else { return }
        let asset = AVURLAsset(url: videoURL)
        nonisolated(unsafe) let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 400, height: 400)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.1, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.1, preferredTimescale: 600)
        let time = CMTime(seconds: keyFrameTime, preferredTimescale: 600)
        if let cgImage = try? await generator.image(at: time).image {
            if !Task.isCancelled {
                keyFrameThumb = UIImage(cgImage: cgImage)
            }
        }
    }

    // MARK: - Reset

    func reset() {
        // Cleanup old video file
        if let url = videoURL {
            try? FileManager.default.removeItem(at: url)
        }
        // Cleanup conversion result
        if let url = resultImageURL {
            try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
        }
        keyFrameTask?.cancel()
        selectedItem = nil
        videoURL = nil
        videoDuration = 0
        trimStart = 0
        trimEnd = 3.0
        keyFramePosition = 0.5

        showTrimmer = false
        showSuccess = false
        errorMessage = nil
        loadProgress = 0
        convertProgress = 0
        thumbnails = []
        keyFrameThumb = nil
        resultImageURL = nil
        resultVideoURL = nil
    }
}
