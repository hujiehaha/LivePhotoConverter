import Foundation
import AVFoundation
import CoreGraphics

enum QualityLevel: String, CaseIterable, Identifiable {
    case low = "Low"
    case medium = "Medium"
    case high = "High"

    var id: String { rawValue }

    var imageMaxWidth: CGFloat {
        switch self {
        case .low: return 640
        case .medium: return 1920
        case .high: return .greatestFiniteMagnitude
        }
    }

    var imageCompressionQuality: CGFloat {
        switch self {
        case .low: return 0.5
        case .medium: return 0.75
        case .high: return 0.9
        }
    }

    var videoBitRate: Int {
        switch self {
        case .low: return 1_000_000
        case .medium: return 8_000_000
        case .high: return 10_000_000
        }
    }

    var subtitle: String {
        switch self {
        case .low: return "640p · Small file"
        case .medium: return "1080p · Balanced"
        case .high: return "Original · Best quality"
        }
    }

    var displayName: String {
        switch self {
        case .low: return String(localized: "quality.low")
        case .medium: return String(localized: "quality.medium")
        case .high: return String(localized: "quality.high")
        }
    }

    var localizedSubtitle: String {
        switch self {
        case .low: return String(localized: "quality.low.subtitle")
        case .medium: return String(localized: "quality.medium.subtitle")
        case .high: return String(localized: "quality.high.subtitle")
        }
    }

    func targetSize(for naturalSize: CGSize, transform: CGAffineTransform) -> CGSize {
        let isRotated = abs(transform.b) == 1 && abs(transform.c) == 1
        let width = isRotated ? naturalSize.height : naturalSize.width
        let height = isRotated ? naturalSize.width : naturalSize.height

        if width <= imageMaxWidth {
            return CGSize(width: width, height: height)
        }

        let scale = imageMaxWidth / width
        // HEVC encoder requires even dimensions
        let w = Int(width * scale) & ~1
        let h = Int(height * scale) & ~1
        return CGSize(width: w, height: h)
    }
}
