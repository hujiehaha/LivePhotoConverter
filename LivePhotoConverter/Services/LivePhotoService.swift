import Foundation
import AVFoundation
import Photos
import UIKit
import ImageIO
import UniformTypeIdentifiers
import CoreMedia

enum LivePhotoError: LocalizedError {
    case noVideoTrack
    case imageExtractionFailed
    case imageWriteFailed
    case exportFailed(String)
    case saveFailed(String)
    case accessDenied

    var errorDescription: String? {
        switch self {
        case .noVideoTrack:
            return String(localized: "error.noVideoTrack")
        case .imageExtractionFailed:
            return String(localized: "error.imageExtractionFailed")
        case .imageWriteFailed:
            return String(localized: "error.imageWriteFailed")
        case .exportFailed(let msg):
            return String(format: String(localized: "error.exportFailed"), msg)
        case .saveFailed(let msg):
            return String(format: String(localized: "error.saveFailed"), msg)
        case .accessDenied:
            return String(localized: "error.accessDenied")
        }
    }
}

struct ConversionResult {
    let imageURL: URL
    let videoURL: URL
}

enum LivePhotoService {

    // MARK: - Public API

    static func convert(
        videoURL: URL,
        startTime: Double,
        endTime: Double,
        quality: QualityLevel,
        stillImageTimeOffset: Double = 0.5,
        onProgress: @escaping @MainActor @Sendable (Double) -> Void = { _ in }
    ) async throws -> ConversionResult {
        let asset = AVURLAsset(url: videoURL)
        let assetIdentifier = UUID().uuidString

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("LivePhoto_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)

        let imageURL = tempDir.appendingPathComponent("live.heic")
        let videoOutputURL = tempDir.appendingPathComponent("live.mov")

        let timeRange = CMTimeRange(
            start: CMTime(seconds: startTime, preferredTimescale: 600),
            end: CMTime(seconds: endTime, preferredTimescale: 600)
        )

        // stillImageTimeOffset is 0.0–1.0 representing position within selected range
        let stillSeconds = startTime + (endTime - startTime) * stillImageTimeOffset
        let stillTime = CMTime(seconds: stillSeconds, preferredTimescale: 600)

        let originalMetadata = try await asset.load(.metadata)
        let creationDate = try? await asset.load(.creationDate)

        await onProgress(0.05)

        // 1. Extract still image
        let cgImage = try await extractFrame(from: asset, at: stillTime, quality: quality)
        await onProgress(0.15)

        // 2. Write image with asset identifier + original metadata
        try writeImage(
            cgImage,
            to: imageURL,
            assetIdentifier: assetIdentifier,
            quality: quality,
            originalMetadata: originalMetadata,
            creationDate: try? await creationDate?.load(.dateValue)
        )
        await onProgress(0.2)

        // 3. Export video with asset identifier + still-image-time metadata
        try await exportVideo(
            from: asset,
            timeRange: timeRange,
            to: videoOutputURL,
            assetIdentifier: assetIdentifier,
            quality: quality,
            stillImageTime: stillTime,
            originalMetadata: originalMetadata,
            onProgress: { exportProgress in
                // Map export progress 0.0–1.0 to overall 0.2–0.9
                onProgress(0.2 + exportProgress * 0.7)
            }
        )

        await onProgress(0.95)
        return ConversionResult(imageURL: imageURL, videoURL: videoOutputURL)
    }

    static func saveToPhotoLibrary(imageURL: URL, videoURL: URL) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            throw LivePhotoError.accessDenied
        }

        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            let imageOptions = PHAssetResourceCreationOptions()
            imageOptions.shouldMoveFile = false
            request.addResource(with: .photo, fileURL: imageURL, options: imageOptions)

            let videoOptions = PHAssetResourceCreationOptions()
            videoOptions.shouldMoveFile = false
            request.addResource(with: .pairedVideo, fileURL: videoURL, options: videoOptions)
        }
    }

    // MARK: - Frame Extraction

    private static func extractFrame(
        from asset: AVAsset,
        at time: CMTime,
        quality: QualityLevel
    ) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.1, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.1, preferredTimescale: 600)

        let maxWidth = quality.imageMaxWidth
        if maxWidth < CGFloat.greatestFiniteMagnitude {
            generator.maximumSize = CGSize(width: maxWidth, height: maxWidth)
        }

        let (image, _) = try await generator.image(at: time)
        return image
    }

    // MARK: - Image Writing

    private static func writeImage(
        _ cgImage: CGImage,
        to url: URL,
        assetIdentifier: String,
        quality: QualityLevel,
        originalMetadata: [AVMetadataItem],
        creationDate: Date?
    ) throws {
        // Check HEIC support without creating a file
        let supportedTypes = CGImageDestinationCopyTypeIdentifiers() as? [String] ?? []
        let imageType: CFString = supportedTypes.contains(UTType.heic.identifier)
            ? UTType.heic.identifier as CFString
            : UTType.jpeg.identifier as CFString

        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL,
            imageType,
            1,
            nil
        ) else {
            throw LivePhotoError.imageWriteFailed
        }

        // Build properties using CFDictionary-compatible types
        var properties: [CFString: Any] = [:]

        // Asset identifier in MakerApple dictionary (key 17)
        let makerApple: [CFString: Any] = [
            "17" as CFString: assetIdentifier as CFString
        ]
        properties[kCGImagePropertyMakerAppleDictionary] = makerApple

        // Compression quality
        properties[kCGImageDestinationLossyCompressionQuality] = quality.imageCompressionQuality as CFNumber

        // Preserve creation date
        if let date = creationDate {
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
            let dateString = formatter.string(from: date)

            properties[kCGImagePropertyExifDictionary] = [
                kCGImagePropertyExifDateTimeOriginal: dateString,
                kCGImagePropertyExifDateTimeDigitized: dateString
            ] as CFDictionary
            properties[kCGImagePropertyTIFFDictionary] = [
                kCGImagePropertyTIFFDateTime: dateString
            ] as CFDictionary
        }

        // Preserve GPS from original video metadata
        if let gpsMetadata = extractGPSFromMetadata(originalMetadata) {
            properties[kCGImagePropertyGPSDictionary] = gpsMetadata as CFDictionary
        }

        CGImageDestinationAddImage(destination, cgImage, properties as CFDictionary)

        guard CGImageDestinationFinalize(destination) else {
            throw LivePhotoError.imageWriteFailed
        }
    }

    // MARK: - Video Export

    private static func exportVideo(
        from asset: AVAsset,
        timeRange: CMTimeRange,
        to outputURL: URL,
        assetIdentifier: String,
        quality: QualityLevel,
        stillImageTime: CMTime,
        originalMetadata: [AVMetadataItem],
        onProgress: @escaping @MainActor @Sendable (Double) -> Void = { _ in }
    ) async throws {
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = timeRange

        let writer = try AVAssetWriter(outputURL: outputURL, fileType: .mov)

        // File-level metadata: content identifier
        let idItem = AVMutableMetadataItem()
        idItem.key = "com.apple.quicktime.content.identifier" as NSString
        idItem.keySpace = .quickTimeMetadata
        idItem.value = assetIdentifier as NSString
        idItem.dataType = "com.apple.metadata.datatype.UTF-8"

        var fileMetadata: [AVMetadataItem] = [idItem]
        for item in originalMetadata {
            let mutableItem = item.mutableCopy() as! AVMutableMetadataItem
            fileMetadata.append(mutableItem)
        }
        writer.metadata = fileMetadata

        // --- Video Track ---
        guard let videoTrack = try await asset.loadTracks(withMediaType: .video).first else {
            throw LivePhotoError.noVideoTrack
        }

        let naturalSize = try await videoTrack.load(.naturalSize)
        let preferredTransform = try await videoTrack.load(.preferredTransform)
        let isPassthrough = quality == .high

        let videoReaderOutput: AVAssetReaderTrackOutput
        let videoWriterInput: AVAssetWriterInput

        if isPassthrough {
            videoReaderOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: nil)
            videoWriterInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil)
            videoWriterInput.transform = preferredTransform
        } else {
            // Decoded BGRA frames arrive in STORAGE orientation (not rotated).
            // Encoder width/height must match storage aspect ratio.
            // The writer input's transform handles display rotation.
            let isRotated = abs(preferredTransform.b) == 1 && abs(preferredTransform.c) == 1
            let displayWidth = isRotated ? naturalSize.height : naturalSize.width
            let maxWidth = quality.imageMaxWidth
            let scale: CGFloat = displayWidth <= maxWidth ? 1.0 : maxWidth / displayWidth

            // Apply scale to STORAGE dimensions (naturalSize)
            let encodeWidth = max(Int(naturalSize.width * scale), 2) & ~1
            let encodeHeight = max(Int(naturalSize.height * scale), 2) & ~1

            videoReaderOutput = AVAssetReaderTrackOutput(track: videoTrack, outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ])

            videoWriterInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.hevc,
                AVVideoWidthKey: encodeWidth,
                AVVideoHeightKey: encodeHeight,
                AVVideoCompressionPropertiesKey: [
                    AVVideoAverageBitRateKey: quality.videoBitRate,
                    AVVideoExpectedSourceFrameRateKey: 30
                ] as [String: Any]
            ])
            videoWriterInput.transform = preferredTransform
        }
        reader.add(videoReaderOutput)
        writer.add(videoWriterInput)

        // --- Audio Track ---
        var audioReaderOutput: AVAssetReaderTrackOutput?
        var audioWriterInput: AVAssetWriterInput?

        if let audioTrack = try? await asset.loadTracks(withMediaType: .audio).first {
            if isPassthrough {
                let aOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: nil)
                let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: nil)
                reader.add(aOutput)
                writer.add(aInput)
                audioReaderOutput = aOutput
                audioWriterInput = aInput
            } else {
                let aOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: [
                    AVFormatIDKey: kAudioFormatLinearPCM,
                    AVLinearPCMBitDepthKey: 16,
                    AVLinearPCMIsBigEndianKey: false,
                    AVLinearPCMIsFloatKey: false,
                    AVLinearPCMIsNonInterleaved: false
                ] as [String: Any])
                let aInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC,
                    AVSampleRateKey: 44100,
                    AVNumberOfChannelsKey: 2,
                    AVEncoderBitRateKey: 128_000
                ] as [String: Any])
                reader.add(aOutput)
                writer.add(aInput)
                audioReaderOutput = aOutput
                audioWriterInput = aInput
            }
        }

        // --- Timed Metadata Track (still-image-time) ---
        let metadataSpec: [String: Any] = [
            kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String:
                "mdta/com.apple.quicktime.still-image-time",
            kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String:
                kCMMetadataBaseDataType_SInt8 as String
        ]

        var formatDesc: CMFormatDescription?
        CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
            allocator: kCFAllocatorDefault,
            metadataType: kCMMetadataFormatType_Boxed,
            metadataSpecifications: [metadataSpec] as CFArray,
            formatDescriptionOut: &formatDesc
        )

        let metadataInput = AVAssetWriterInput(
            mediaType: .metadata,
            outputSettings: nil,
            sourceFormatHint: formatDesc
        )
        let metadataAdaptor = AVAssetWriterInputMetadataAdaptor(assetWriterInput: metadataInput)
        writer.add(metadataInput)

        // --- Start ---
        reader.startReading()
        writer.startWriting()
        writer.startSession(atSourceTime: timeRange.start)

        // Write still-image-time marker
        let stillItem = AVMutableMetadataItem()
        stillItem.key = "com.apple.quicktime.still-image-time" as NSString
        stillItem.keySpace = .quickTimeMetadata
        stillItem.value = 0 as NSNumber
        stillItem.dataType = kCMMetadataBaseDataType_SInt8 as String

        let timedGroup = AVTimedMetadataGroup(
            items: [stillItem],
            timeRange: CMTimeRange(
                start: stillImageTime,
                duration: CMTime(value: 1, timescale: 600)
            )
        )
        metadataAdaptor.append(timedGroup)
        metadataInput.markAsFinished()

        // --- Copy samples concurrently (reader needs both tracks consumed together) ---
        let rangeDuration = CMTimeGetSeconds(timeRange.duration)
        let rangeStart = CMTimeGetSeconds(timeRange.start)
        nonisolated(unsafe) let vOut = videoReaderOutput
        nonisolated(unsafe) let vIn = videoWriterInput
        if let aOutput = audioReaderOutput, let aInput = audioWriterInput {
            nonisolated(unsafe) let aOut = aOutput
            nonisolated(unsafe) let aIn = aInput
            async let videoCopy: Void = copySamples(from: vOut, to: vIn, label: "video",
                                                     totalDuration: rangeDuration, timeRangeStart: rangeStart,
                                                     onProgress: onProgress)
            async let audioCopy: Void = copySamples(from: aOut, to: aIn, label: "audio")
            _ = await (videoCopy, audioCopy)
        } else {
            await copySamples(from: vOut, to: vIn, label: "video",
                              totalDuration: rangeDuration, timeRangeStart: rangeStart,
                              onProgress: onProgress)
        }

        await writer.finishWriting()

        if writer.status == .failed {
            throw LivePhotoError.exportFailed(writer.error?.localizedDescription ?? "Unknown error")
        }
    }

    // MARK: - Sample Copying

    private static func copySamples(
        from output: AVAssetReaderTrackOutput,
        to input: AVAssetWriterInput,
        label: String,
        totalDuration: Double = 0,
        timeRangeStart: Double = 0,
        onProgress: @escaping @MainActor @Sendable (Double) -> Void = { _ in }
    ) async {
        // Use nonisolated(unsafe) to silence Sendable warnings for AV types
        // These are safe because we only access them on the dedicated serial queue
        nonisolated(unsafe) let output = output
        nonisolated(unsafe) let input = input
        await withCheckedContinuation { continuation in
            let queue = DispatchQueue(label: "com.livephotoconverter.\(label)")
            var lastReportedPercent = -1
            input.requestMediaDataWhenReady(on: queue) {
                while input.isReadyForMoreMediaData {
                    if let buffer = output.copyNextSampleBuffer() {
                        if totalDuration > 0 && label == "video" {
                            let pts = CMSampleBufferGetPresentationTimeStamp(buffer)
                            let seconds = CMTimeGetSeconds(pts)
                            if seconds.isFinite {
                                let elapsed = seconds - timeRangeStart
                                let fraction = Swift.min(Swift.max(elapsed / totalDuration, 0), 1)
                                let percent = Int(fraction * 50)
                                if percent != lastReportedPercent {
                                    lastReportedPercent = percent
                                    Task { @MainActor in
                                        onProgress(fraction)
                                    }
                                }
                            }
                        }
                        input.append(buffer)
                    } else {
                        input.markAsFinished()
                        continuation.resume()
                        return
                    }
                }
            }
        }
    }

    // MARK: - GPS Extraction

    private static func extractGPSFromMetadata(_ metadata: [AVMetadataItem]) -> [String: Any]? {
        for item in metadata {
            if item.identifier == .quickTimeMetadataLocationISO6709 {
                // Access directly via key-value to avoid deprecated .value
                guard let rawValue = item.value(forKeyPath: "value") as? String else { continue }
                let pattern = /([+-]\d+\.\d+)([+-]\d+\.\d+)/
                if let match = rawValue.firstMatch(of: pattern) {
                    let lat = Double(match.1) ?? 0
                    let lon = Double(match.2) ?? 0
                    return [
                        kCGImagePropertyGPSLatitude as String: abs(lat),
                        kCGImagePropertyGPSLatitudeRef as String: lat >= 0 ? "N" : "S",
                        kCGImagePropertyGPSLongitude as String: abs(lon),
                        kCGImagePropertyGPSLongitudeRef as String: lon >= 0 ? "E" : "W"
                    ]
                }
            }
        }
        return nil
    }
}
