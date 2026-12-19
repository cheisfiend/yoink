import Foundation

enum VideoPlatform: String, Codable, Sendable {
    case youtube = "YouTube"
    case tiktok = "TikTok"
    case instagram = "Instagram"
    case twitter = "X / Twitter"
    case reddit = "Reddit"
    case vimeo = "Vimeo"
    case twitch = "Twitch"
    case facebook = "Facebook"
    case threads = "Threads"
    case other = "Video"

    var symbolName: String {
        switch self {
        case .youtube: "play.rectangle.fill"
        case .tiktok: "music.note"
        case .instagram: "camera.fill"
        case .twitter: "bubble.left.fill"
        case .reddit: "text.bubble.fill"
        case .vimeo: "video.fill"
        case .twitch: "tv.fill"
        case .facebook: "person.2.fill"
        case .threads: "at"
        case .other: "globe"
        }
    }
}

struct VideoMetadata: Equatable, Sendable {
    let url: String
    let title: String
    let uploader: String?
    let durationSeconds: Double?
    let thumbnailURL: URL?
    let maxHeight: Int?
    let platform: VideoPlatform

    var formattedDuration: String? {
        guard let durationSeconds, durationSeconds.isFinite, durationSeconds > 0 else { return nil }
        let total = Int(durationSeconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        } else {
            return String(format: "%d:%02d", minutes, seconds)
        }
    }

    var resolutionLabel: String? {
        guard let maxHeight, maxHeight > 0 else { return nil }
        if maxHeight >= 2160 { return "4K" }
        if maxHeight >= 1440 { return "1440p" }
        return "\(maxHeight)p"
    }
}
