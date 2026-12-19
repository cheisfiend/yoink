import Foundation

enum VideoQuality: String, CaseIterable, Identifiable, Codable, Sendable {
    case best
    case p2160
    case p1080
    case p720
    case p480
    case audioOnly

    var id: String { rawValue }

    var label: String {
        switch self {
        case .best: "Best Available"
        case .p2160: "4K (2160p)"
        case .p1080: "1080p HD"
        case .p720: "720p HD"
        case .p480: "480p"
        case .audioOnly: "Audio Only (M4A)"
        }
    }

    var shortLabel: String {
        switch self {
        case .best: "Best"
        case .p2160: "4K"
        case .p1080: "1080p"
        case .p720: "720p"
        case .p480: "480p"
        case .audioOnly: "Audio"
        }
    }

    var isAudioOnly: Bool {
        self == .audioOnly
    }

    /// Builds a yt-dlp format selector string preferring high quality and compatible codecs.
    func ytDlpFormatSelector(for container: VideoContainer, hasFFmpeg: Bool) -> String {
        if self == .audioOnly {
            return hasFFmpeg ? "bestaudio/best" : "bestaudio[ext=m4a]/bestaudio/best"
        }

        let maxHeight: Int? = switch self {
        case .best: nil
        case .p2160: 2160
        case .p1080: 1080
        case .p720: 720
        case .p480: 480
        case .audioOnly: nil
        }

        let heightClause = maxHeight.map { "[height<=\($0)]" } ?? ""

        if !hasFFmpeg {
            return "best\(heightClause)[ext=mp4]/best\(heightClause)/best"
        }

        switch container {
        case .mp4:
            // Prefer MP4/H.264/AAC or best video+audio remuxed/merged into MP4.
            // Using bestvideo+bestaudio with format sort guarantees highest quality while staying MP4-friendly.
            return "bv*\(heightClause)+ba/b\(heightClause)"
        case .mkv, .original:
            return "bv*\(heightClause)+ba/b\(heightClause)"
        }
    }
}

enum VideoContainer: String, CaseIterable, Identifiable, Codable, Sendable {
    case mp4
    case mkv
    case original

    var id: String { rawValue }

    var label: String {
        switch self {
        case .mp4: "MP4 (Compatible)"
        case .mkv: "MKV"
        case .original: "Original"
        }
    }

    var shortLabel: String {
        switch self {
        case .mp4: "MP4"
        case .mkv: "MKV"
        case .original: "Auto"
        }
    }
}

struct DownloadOptions: Sendable {
    var quality: VideoQuality
    var container: VideoContainer
    var outputDirectory: URL
    var embedMetadata: Bool
    var embedThumbnail: Bool
    var downloadSubtitles: Bool
    var useBrowserCookies: Bool
    var browserName: String
}
