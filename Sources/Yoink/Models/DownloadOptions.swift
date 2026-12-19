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
        case .audioOnly: "Audio Only"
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
            if container == .webm {
                return "best\(heightClause)[ext=webm]/best\(heightClause)/best"
            }
            return "best\(heightClause)[ext=mp4]/best\(heightClause)/best"
        }

        switch container {
        case .mp4:
            // Prefer MP4/H.264/AAC or best video+audio remuxed/merged into MP4.
            // Using bestvideo+bestaudio with format sort guarantees highest quality while staying MP4-friendly.
            return "bv*\(heightClause)+ba/b\(heightClause)"
        case .mov:
            // Prefer H.264 + AAC so streams remux cleanly into a QuickTime-compatible .mov without re-encoding.
            return "bv*\(heightClause)[vcodec^=avc]+ba[acodec^=mp4a]/bv*\(heightClause)[vcodec^=avc]+ba[ext=m4a]/b\(heightClause)[vcodec^=avc]/bv*\(heightClause)[ext=mp4]+ba[ext=m4a]/b\(heightClause)[ext=mp4]/bv*\(heightClause)+ba/b\(heightClause)"
        case .webm:
            // Prefer native WebM streams (VP9/AV1 + Opus) to avoid transcoding when available.
            return "bv*\(heightClause)[ext=webm]+ba[ext=webm]/bv*\(heightClause)+ba/b\(heightClause)"
        case .mkv, .original:
            return "bv*\(heightClause)+ba/b\(heightClause)"
        }
    }
}

enum VideoContainer: String, CaseIterable, Identifiable, Codable, Sendable {
    case mp4
    case mov
    case webm
    case mkv
    case original

    var id: String { rawValue }

    var label: String {
        switch self {
        case .mp4: "MP4 (Compatible)"
        case .mov: "MOV (QuickTime)"
        case .webm: "WebM"
        case .mkv: "MKV"
        case .original: "Original"
        }
    }

    var shortLabel: String {
        switch self {
        case .mp4: "MP4"
        case .mov: "MOV"
        case .webm: "WebM"
        case .mkv: "MKV"
        case .original: "Auto"
        }
    }

    var supportsEmbeddedSubtitles: Bool {
        switch self {
        case .mp4, .webm, .mkv: true
        case .mov, .original: false
        }
    }

    var supportsEmbeddedThumbnail: Bool {
        self != .webm
    }
}

enum AudioFormat: String, CaseIterable, Identifiable, Codable, Sendable {
    case m4a
    case mp3Low
    case mp3High
    case lossless

    var id: String { rawValue }

    var label: String {
        switch self {
        case .m4a: "M4A (AAC)"
        case .mp3Low: "MP3 (Low — 128 kbps)"
        case .mp3High: "MP3 (High — 320 kbps)"
        case .lossless: "Lossless (FLAC)"
        }
    }

    var shortLabel: String {
        switch self {
        case .m4a: "M4A"
        case .mp3Low: "MP3 128k"
        case .mp3High: "MP3 320k"
        case .lossless: "FLAC"
        }
    }

    var ytDlpAudioFormat: String {
        switch self {
        case .m4a: "m4a"
        case .mp3Low, .mp3High: "mp3"
        case .lossless: "flac"
        }
    }

    var ytDlpAudioQuality: String {
        switch self {
        case .m4a: "0"
        case .mp3Low: "128"
        case .mp3High: "320"
        case .lossless: "0"
        }
    }
}

struct DownloadOptions: Sendable {
    var quality: VideoQuality
    var container: VideoContainer
    var audioFormat: AudioFormat
    var outputDirectory: URL
    var embedMetadata: Bool
    var embedThumbnail: Bool
    var downloadSubtitles: Bool
    var useBrowserCookies: Bool
    var browserName: String
}
