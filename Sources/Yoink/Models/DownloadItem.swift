import Foundation

enum DownloadState: Equatable, Sendable {
    case queued
    case preparing
    case downloading
    case processing
    case completed
    case cancelled
    case failed(String)

    var isActive: Bool {
        switch self {
        case .queued, .preparing, .downloading, .processing:
            true
        case .completed, .cancelled, .failed:
            false
        }
    }

    var statusText: String {
        switch self {
        case .queued: "Queued"
        case .preparing: "Preparing…"
        case .downloading: "Downloading…"
        case .processing: "Merging & finalizing…"
        case .completed: "Completed"
        case .cancelled: "Cancelled"
        case .failed(let message): message
        }
    }
}

struct DownloadItem: Identifiable, Equatable, Sendable {
    let id: UUID
    let url: String
    var title: String
    var uploader: String?
    var platform: VideoPlatform
    var quality: VideoQuality
    var container: VideoContainer
    var audioFormat: AudioFormat
    var outputDirectory: URL
    var thumbnailURL: URL?
    var state: DownloadState
    var progress: Double // 0.0 ... 1.0
    var speed: String?
    var eta: String?
    var totalSize: String?
    var outputFileURL: URL?
    let createdAt: Date

    init(
        id: UUID = UUID(),
        url: String,
        title: String? = nil,
        uploader: String? = nil,
        platform: VideoPlatform,
        quality: VideoQuality,
        container: VideoContainer,
        audioFormat: AudioFormat = .m4a,
        outputDirectory: URL,
        thumbnailURL: URL? = nil,
        state: DownloadState = .preparing,
        progress: Double = 0,
        speed: String? = nil,
        eta: String? = nil,
        totalSize: String? = nil,
        outputFileURL: URL? = nil,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.url = url
        self.title = title ?? Self.fallbackTitle(for: url, platform: platform)
        self.uploader = uploader
        self.platform = platform
        self.quality = quality
        self.container = container
        self.audioFormat = audioFormat
        self.outputDirectory = outputDirectory
        self.thumbnailURL = thumbnailURL
        self.state = state
        self.progress = progress
        self.speed = speed
        self.eta = eta
        self.totalSize = totalSize
        self.outputFileURL = outputFileURL
        self.createdAt = createdAt
    }

    private static func fallbackTitle(for urlString: String, platform: VideoPlatform) -> String {
        guard let url = URL(string: urlString), let host = url.host else {
            return "\(platform.rawValue) Video"
        }
        return "\(platform.rawValue) • \(host.replacingOccurrences(of: "www.", with: ""))"
    }
}
