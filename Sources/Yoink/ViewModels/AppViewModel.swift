import AppKit
import Foundation
import SwiftUI

@MainActor
final class AppViewModel: ObservableObject {
    // MARK: - Input & Preview
    @Published var urlInput: String = "" {
        didSet {
            handleURLInputChanged()
        }
    }
    @Published private(set) var normalizedURL: String?
    @Published private(set) var detectedPlatform: VideoPlatform?
    @Published private(set) var previewMetadata: VideoMetadata?
    @Published private(set) var isFetchingPreview: Bool = false
    @Published private(set) var previewError: String?

    // MARK: - Downloads
    @Published var downloads: [DownloadItem] = []

    // MARK: - Dependencies
    @Published private(set) var tools: ToolPaths
    @Published private(set) var ytDlpVersion: String?
    @Published private(set) var ffmpegVersion: String?
    @Published var isInstallingDependency: Bool = false
    @Published var dependencyLog: String = ""
    @Published var dependencyStatusMessage: String?

    // MARK: - Persisted Settings
    @AppStorage("downloadDirectoryPath") private var storedDownloadDirectoryPath: String = ""
    @AppStorage("defaultQuality") private var storedQualityRaw: String = VideoQuality.best.rawValue
    @AppStorage("defaultContainer") private var storedContainerRaw: String = VideoContainer.mp4.rawValue
    @AppStorage("defaultAudioFormat") private var storedAudioFormatRaw: String = AudioFormat.m4a.rawValue
    @AppStorage("embedMetadata") var embedMetadata: Bool = true
    @AppStorage("embedThumbnail") var embedThumbnail: Bool = true
    @AppStorage("downloadSubtitles") var downloadSubtitles: Bool = false
    @AppStorage("useBrowserCookies") var useBrowserCookies: Bool = false
    @AppStorage("browserName") var browserName: String = "safari"
    @AppStorage("autoFetchPreview") var autoFetchPreview: Bool = true
    @AppStorage("customYtDlpPath") var customYtDlpPath: String = "" {
        didSet { refreshTools() }
    }
    @AppStorage("customFFmpegPath") var customFFmpegPath: String = "" {
        didSet { refreshTools() }
    }

    @Published var selectedQuality: VideoQuality = .best {
        didSet { storedQualityRaw = selectedQuality.rawValue }
    }
    @Published var selectedContainer: VideoContainer = .mp4 {
        didSet { storedContainerRaw = selectedContainer.rawValue }
    }
    @Published var selectedAudioFormat: AudioFormat = .m4a {
        didSet { storedAudioFormatRaw = selectedAudioFormat.rawValue }
    }
    @Published var outputDirectory: URL

    @Published var alertMessage: String?

    private var activeHandles: [UUID: DownloadProcessHandle] = [:]
    private var previewTask: Task<Void, Never>?

    init() {
        let initialQuality = VideoQuality(rawValue: UserDefaults.standard.string(forKey: "defaultQuality") ?? "") ?? .best
        let initialContainer = VideoContainer(rawValue: UserDefaults.standard.string(forKey: "defaultContainer") ?? "") ?? .mp4
        let initialAudioFormat = AudioFormat(rawValue: UserDefaults.standard.string(forKey: "defaultAudioFormat") ?? "") ?? .m4a
        let fallbackDownloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads", isDirectory: true)
        let savedPath = UserDefaults.standard.string(forKey: "downloadDirectoryPath") ?? ""
        let initialDir: URL
        if !savedPath.isEmpty, FileManager.default.fileExists(atPath: savedPath) {
            initialDir = URL(fileURLWithPath: savedPath, isDirectory: true)
        } else {
            initialDir = fallbackDownloads
        }

        let customYt = UserDefaults.standard.string(forKey: "customYtDlpPath") ?? ""
        let customFf = UserDefaults.standard.string(forKey: "customFFmpegPath") ?? ""
        self.tools = ToolLocator.locateAll(customYtDlpPath: customYt, customFFmpegPath: customFf)
        self.selectedQuality = initialQuality
        self.selectedContainer = initialContainer
        self.selectedAudioFormat = initialAudioFormat
        self.outputDirectory = initialDir

        Task {
            await loadToolVersions()
        }
    }

    var canDownload: Bool {
        normalizedURL != nil && tools.hasYtDlp
    }

    var hasActiveDownloads: Bool {
        downloads.contains { $0.state.isActive }
    }

    var hasCompletedOrFinishedDownloads: Bool {
        downloads.contains { !$0.state.isActive }
    }

    var displayOutputFolderName: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let path = outputDirectory.path
        if path == home { return "Home" }
        if path == home + "/Downloads" { return "Downloads" }
        return outputDirectory.lastPathComponent
    }

    var abbreviatedOutputPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if outputDirectory.path.hasPrefix(home) {
            return "~" + outputDirectory.path.dropFirst(home.count)
        }
        return outputDirectory.path
    }

    // MARK: - Clipboard & Input

    func pasteFromClipboard() {
        let pasteboard = NSPasteboard.general
        guard let string = pasteboard.stringForContents ?? pasteboard.string(forType: .string) else {
            return
        }
        let cleaned = string.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleaned.isEmpty {
            urlInput = cleaned
        }
    }

    func handleDroppedString(_ dropped: String) {
        if let valid = URLClassifier.extractValidURL(from: dropped) {
            urlInput = valid
        }
    }

    func clearURL() {
        previewTask?.cancel()
        urlInput = ""
        normalizedURL = nil
        detectedPlatform = nil
        previewMetadata = nil
        previewError = nil
        isFetchingPreview = false
    }

    private func handleURLInputChanged() {
        previewTask?.cancel()
        previewError = nil

        guard let valid = URLClassifier.extractValidURL(from: urlInput) else {
            normalizedURL = nil
            detectedPlatform = nil
            previewMetadata = nil
            isFetchingPreview = false
            return
        }

        let changedURL = normalizedURL != valid
        normalizedURL = valid
        detectedPlatform = URLClassifier.classify(valid)

        if changedURL {
            previewMetadata = nil
        }

        if autoFetchPreview && tools.hasYtDlp && changedURL {
            schedulePreviewFetch(for: valid)
        }
    }

    func fetchPreviewNow() {
        guard let valid = normalizedURL else { return }
        previewTask?.cancel()
        schedulePreviewFetch(for: valid, immediate: true)
    }

    private func schedulePreviewFetch(for url: String, immediate: Bool = false) {
        isFetchingPreview = true
        previewError = nil

        let currentTools = tools
        let cookies = useBrowserCookies
        let browser = browserName

        previewTask = Task { [weak self] in
            if !immediate {
                try? await Task.sleep(for: .milliseconds(450))
            }
            guard !Task.isCancelled else { return }

            do {
                let metadata = try await YtDlpService.fetchMetadata(
                    for: url,
                    tools: currentTools,
                    useBrowserCookies: cookies,
                    browserName: browser
                )
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.normalizedURL == url else { return }
                    self.previewMetadata = metadata
                    self.isFetchingPreview = false
                }
            } catch {
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.normalizedURL == url else { return }
                    self.previewMetadata = nil
                    self.isFetchingPreview = false
                    self.previewError = error.localizedDescription
                }
            }
        }
    }

    // MARK: - Folder Selection

    func chooseOutputDirectory() {
        let panel = NSOpenPanel()
        panel.title = "Choose Download Folder"
        panel.prompt = "Select"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = outputDirectory

        if panel.runModal() == .OK, let url = panel.url {
            outputDirectory = url
            storedDownloadDirectoryPath = url.path
        }
    }

    func revealOutputDirectory() {
        NSWorkspace.shared.open(outputDirectory)
    }

    // MARK: - Downloads

    func startDownload() {
        guard let url = normalizedURL else { return }
        guard tools.hasYtDlp else {
            alertMessage = "yt-dlp is required to download videos. Install it using the banner above or locate it in Settings."
            return
        }

        let matchingPreview = (previewMetadata?.url == url) ? previewMetadata : nil
        let item = DownloadItem(
            url: url,
            title: matchingPreview?.title,
            uploader: matchingPreview?.uploader,
            platform: matchingPreview?.platform ?? URLClassifier.classify(url),
            quality: selectedQuality,
            container: selectedContainer,
            audioFormat: selectedAudioFormat,
            outputDirectory: outputDirectory,
            thumbnailURL: matchingPreview?.thumbnailURL,
            state: .preparing
        )

        downloads.insert(item, at: 0)
        let options = DownloadOptions(
            quality: selectedQuality,
            container: selectedContainer,
            audioFormat: selectedAudioFormat,
            outputDirectory: outputDirectory,
            embedMetadata: embedMetadata,
            embedThumbnail: embedThumbnail,
            downloadSubtitles: downloadSubtitles,
            useBrowserCookies: useBrowserCookies,
            browserName: browserName
        )

        launchDownload(for: item, options: options)

        // Reset input cleanly so the user can immediately paste the next link.
        clearURL()
    }

    func retryDownload(_ item: DownloadItem) {
        guard let index = downloads.firstIndex(where: { $0.id == item.id }) else { return }
        guard tools.hasYtDlp else {
            alertMessage = "yt-dlp is required to download videos."
            return
        }

        downloads[index].state = .preparing
        downloads[index].progress = 0
        downloads[index].speed = nil
        downloads[index].eta = nil
        downloads[index].outputFileURL = nil

        let options = DownloadOptions(
            quality: item.quality,
            container: item.container,
            audioFormat: item.audioFormat,
            outputDirectory: item.outputDirectory,
            embedMetadata: embedMetadata,
            embedThumbnail: embedThumbnail,
            downloadSubtitles: downloadSubtitles,
            useBrowserCookies: useBrowserCookies,
            browserName: browserName
        )
        launchDownload(for: downloads[index], options: options)
    }

    func cancelDownload(_ item: DownloadItem) {
        if let handle = activeHandles[item.id] {
            handle.cancel()
            activeHandles.removeValue(forKey: item.id)
        }
        if let index = downloads.firstIndex(where: { $0.id == item.id }) {
            downloads[index].state = .cancelled
            downloads[index].speed = nil
            downloads[index].eta = nil
        }
    }

    func removeDownload(_ item: DownloadItem) {
        if item.state.isActive {
            cancelDownload(item)
        }
        downloads.removeAll { $0.id == item.id }
    }

    func clearFinishedDownloads() {
        downloads.removeAll { !$0.state.isActive }
    }

    func revealInFinder(_ item: DownloadItem) {
        if let fileURL = item.outputFileURL, FileManager.default.fileExists(atPath: fileURL.path) {
            NSWorkspace.shared.activateFileViewerSelecting([fileURL])
        } else {
            NSWorkspace.shared.open(item.outputDirectory)
        }
    }

    func openFile(_ item: DownloadItem) {
        if let fileURL = item.outputFileURL, FileManager.default.fileExists(atPath: fileURL.path) {
            NSWorkspace.shared.open(fileURL)
        } else {
            revealInFinder(item)
        }
    }

    private func launchDownload(for item: DownloadItem, options: DownloadOptions) {
        let itemID = item.id
        let currentTools = tools
        let hasPreview = item.thumbnailURL != nil && item.uploader != nil

        // If preview wasn't fetched before clicking Download, grab metadata in parallel so the row gets title/thumbnail.
        if !hasPreview {
            Task { [weak self] in
                guard let metadata = try? await YtDlpService.fetchMetadata(
                    for: item.url,
                    tools: currentTools,
                    useBrowserCookies: options.useBrowserCookies,
                    browserName: options.browserName
                ) else { return }
                await MainActor.run {
                    guard let self, let idx = self.downloads.firstIndex(where: { $0.id == itemID }) else { return }
                    self.downloads[idx].title = metadata.title
                    self.downloads[idx].uploader = metadata.uploader
                    self.downloads[idx].thumbnailURL = metadata.thumbnailURL
                    self.downloads[idx].platform = metadata.platform
                }
            }
        }

        do {
            let handle = try YtDlpService.startDownload(
                urlString: item.url,
                options: options,
                tools: currentTools
            ) { [weak self] event in
                Task { @MainActor in
                    self?.handleDownloadEvent(event, for: itemID)
                }
            }
            activeHandles[itemID] = handle
        } catch {
            if let idx = downloads.firstIndex(where: { $0.id == itemID }) {
                downloads[idx].state = .failed(error.localizedDescription)
            }
        }
    }

    private func handleDownloadEvent(_ event: DownloadEvent, for itemID: UUID) {
        guard let idx = downloads.firstIndex(where: { $0.id == itemID }) else { return }

        switch event {
        case .state(let newState):
            if downloads[idx].state.isActive {
                downloads[idx].state = newState
            }
        case .progress(let fraction, let speed, let eta, let totalSize):
            downloads[idx].progress = max(downloads[idx].progress, fraction)
            if let speed { downloads[idx].speed = speed }
            if let eta { downloads[idx].eta = eta }
            if let totalSize { downloads[idx].totalSize = totalSize }
        case .metadata(let title, let uploader, let thumbnailURL):
            if let title, !title.isEmpty { downloads[idx].title = title }
            if let uploader { downloads[idx].uploader = uploader }
            if let thumbnailURL { downloads[idx].thumbnailURL = thumbnailURL }
        case .outputFile(let fileURL):
            downloads[idx].outputFileURL = fileURL
        case .finished(let success, let errorMessage):
            activeHandles.removeValue(forKey: itemID)
            downloads[idx].speed = nil
            downloads[idx].eta = nil
            if downloads[idx].state == .cancelled {
                return
            }
            if success {
                downloads[idx].progress = 1.0
                downloads[idx].state = .completed
            } else {
                downloads[idx].state = .failed(errorMessage ?? "Download failed.")
            }
        }
    }

    // MARK: - Tool Management

    func refreshTools() {
        tools = ToolLocator.locateAll(customYtDlpPath: customYtDlpPath, customFFmpegPath: customFFmpegPath)
        Task {
            await loadToolVersions()
        }
    }

    func loadToolVersions() async {
        if let ytDlp = tools.ytDlp {
            ytDlpVersion = await ToolLocator.readVersion(of: ytDlp)
        } else {
            ytDlpVersion = nil
        }

        if let ffmpeg = tools.ffmpeg {
            if let line = await ToolLocator.readVersion(of: ffmpeg, arguments: ["-version"]) {
                ffmpegVersion = line.components(separatedBy: " Copyright").first ?? line
            } else {
                ffmpegVersion = "Installed"
            }
        } else {
            ffmpegVersion = nil
        }
    }

    func installWithHomebrew(formula: String) {
        guard let brew = tools.brew else {
            copyCommand("brew install \(formula)")
            dependencyStatusMessage = "Homebrew was not found. The command was copied to your clipboard."
            return
        }
        guard !isInstallingDependency else { return }

        isInstallingDependency = true
        dependencyLog = "Running brew install \(formula)…"
        dependencyStatusMessage = "Installing \(formula)…"

        let currentTools = tools
        Task { [weak self] in
            let status = await YtDlpService.runToolCommand(
                executable: brew,
                arguments: ["install", formula],
                tools: currentTools
            ) { [weak self] line in
                Task { @MainActor in
                    self?.dependencyLog = line
                }
            }
            await MainActor.run {
                guard let self else { return }
                self.isInstallingDependency = false
                if status == 0 {
                    self.dependencyStatusMessage = "\(formula) installed successfully."
                    self.refreshTools()
                    if self.normalizedURL != nil && self.autoFetchPreview {
                        self.fetchPreviewNow()
                    }
                } else {
                    self.dependencyStatusMessage = "Installation failed. You can run 'brew install \(formula)' in Terminal."
                }
            }
        }
    }

    func updateYtDlp() {
        guard let brew = tools.brew, tools.ytDlp?.path.contains("/homebrew/") == true || tools.ytDlp?.path.contains("/usr/local/") == true else {
            guard let ytDlp = tools.ytDlp else { return }
            isInstallingDependency = true
            dependencyStatusMessage = "Updating yt-dlp…"
            let currentTools = tools
            Task { [weak self] in
                let status = await YtDlpService.runToolCommand(executable: ytDlp, arguments: ["-U"], tools: currentTools) { [weak self] line in
                    Task { @MainActor in
                        self?.dependencyLog = line
                    }
                }
                await MainActor.run {
                    guard let self else { return }
                    self.isInstallingDependency = false
                    self.dependencyStatusMessage = status == 0 ? "yt-dlp is up to date." : "Could not update yt-dlp."
                    self.refreshTools()
                }
            }
            return
        }

        isInstallingDependency = true
        dependencyStatusMessage = "Updating yt-dlp via Homebrew…"
        let currentTools = tools
        Task { [weak self] in
            let status = await YtDlpService.runToolCommand(
                executable: brew,
                arguments: ["upgrade", "yt-dlp"],
                tools: currentTools
            ) { [weak self] line in
                Task { @MainActor in
                    self?.dependencyLog = line
                }
            }
            await MainActor.run {
                guard let self else { return }
                self.isInstallingDependency = false
                self.dependencyStatusMessage = status == 0 ? "yt-dlp updated." : "yt-dlp is already up to date (or check Terminal)."
                self.refreshTools()
            }
        }
    }

    func locateCustomBinary(for name: String) {
        let panel = NSOpenPanel()
        panel.title = "Locate \(name) Executable"
        panel.prompt = "Select"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true)
        if panel.runModal() == .OK, let url = panel.url {
            if name == "yt-dlp" {
                customYtDlpPath = url.path
            } else if name == "ffmpeg" {
                customFFmpegPath = url.path
            }
        }
    }

    func copyCommand(_ command: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
    }
}

private extension NSPasteboard {
    var stringForContents: String? {
        string(forType: .URL) ?? string(forType: .string)
    }
}
