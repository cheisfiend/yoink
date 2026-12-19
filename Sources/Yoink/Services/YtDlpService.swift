import Foundation

enum DownloadEvent: Sendable {
    case state(DownloadState)
    case progress(fraction: Double, speed: String?, eta: String?, totalSize: String?)
    case metadata(title: String?, uploader: String?, thumbnailURL: URL?)
    case outputFile(URL)
    case finished(success: Bool, errorMessage: String?)
}

final class DownloadProcessHandle: @unchecked Sendable {
    private let lock = NSLock()
    private let process: Process
    private var cancelled = false

    init(process: Process) {
        self.process = process
    }

    var wasCancelled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return cancelled
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let isRunning = process.isRunning
        let pid = process.processIdentifier
        lock.unlock()

        guard isRunning else { return }
        // Signal the process group if possible so child ffmpeg exits too.
        if pid > 0 {
            _ = kill(-pid, SIGTERM)
        }
        process.terminate()
    }
}

enum YtDlpError: LocalizedError {
    case missingYtDlp
    case processFailed(String)
    case invalidResponse

    var errorDescription: String? {
        switch self {
        case .missingYtDlp:
            "yt-dlp is not installed."
        case .processFailed(let message):
            message
        case .invalidResponse:
            "Could not read video information from this link."
        }
    }
}

enum YtDlpService {
    private static let progressPrefix = "__YOINK_PROGRESS__:"
    private static let filePrefix = "__YOINK_FILE__:"

    static func fetchMetadata(
        for urlString: String,
        tools: ToolPaths,
        useBrowserCookies: Bool,
        browserName: String
    ) async throws -> VideoMetadata {
        guard let ytDlp = tools.ytDlp else {
            throw YtDlpError.missingYtDlp
        }

        let environment = tools.environment()
        var args = [
            "--dump-single-json",
            "--no-playlist",
            "--skip-download",
            "--no-warnings",
            "--no-color",
            "--socket-timeout", "15"
        ]
        if useBrowserCookies && !browserName.isEmpty {
            args.append(contentsOf: ["--cookies-from-browser", browserName])
        }
        args.append(urlString)

        let (status, stdout, stderr) = try await runCaptured(
            executable: ytDlp,
            arguments: args,
            environment: environment
        )

        guard status == 0, !stdout.isEmpty else {
            throw YtDlpError.processFailed(cleanErrorMessage(from: stderr.isEmpty ? stdout : stderr))
        }

        // yt-dlp occasionally outputs non-JSON lines before the JSON object.
        let jsonText: String
        if let braceIndex = stdout.firstIndex(of: "{") {
            jsonText = String(stdout[braceIndex...])
        } else {
            throw YtDlpError.invalidResponse
        }

        guard let data = jsonText.data(using: .utf8),
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw YtDlpError.invalidResponse
        }

        let title = (json["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let uploader = (json["uploader"] as? String)
            ?? (json["channel"] as? String)
            ?? (json["creator"] as? String)
        let duration = (json["duration"] as? Double)
            ?? (json["duration"] as? Int).map(Double.init)
        let thumbnailString = json["thumbnail"] as? String
        let thumbnailURL = thumbnailString.flatMap(URL.init(string:))

        var maxHeight = (json["height"] as? Int) ?? 0
        if let formats = json["formats"] as? [[String: Any]] {
            for format in formats {
                if let h = format["height"] as? Int, h > maxHeight {
                    maxHeight = h
                }
            }
        }

        return VideoMetadata(
            url: urlString,
            title: (title?.isEmpty == false ? title! : "Untitled Video"),
            uploader: uploader?.trimmingCharacters(in: .whitespacesAndNewlines),
            durationSeconds: duration,
            thumbnailURL: thumbnailURL,
            maxHeight: maxHeight > 0 ? maxHeight : nil,
            platform: URLClassifier.classify(urlString)
        )
    }

    static func startDownload(
        urlString: String,
        options: DownloadOptions,
        tools: ToolPaths,
        onEvent: @escaping @Sendable (DownloadEvent) -> Void
    ) throws -> DownloadProcessHandle {
        guard let ytDlp = tools.ytDlp else {
            throw YtDlpError.missingYtDlp
        }

        // Ensure output directory exists
        try FileManager.default.createDirectory(at: options.outputDirectory, withIntermediateDirectories: true)

        var args = buildDownloadArguments(urlString: urlString, options: options, tools: tools)
        // Put the URL last after `--` so URLs starting with `-` are always handled safely.
        args.append("--")
        args.append(urlString)

        let process = Process()
        process.executableURL = ytDlp
        process.arguments = args
        process.currentDirectoryURL = options.outputDirectory
        process.environment = tools.environment()

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe

        let handle = DownloadProcessHandle(process: process)
        let lineBuffer = LockedBuffer()
        let errLines = LockedLines()
        let fileTracker = LockedFileURL()

        let processLine: @Sendable (String, Bool) -> Void = { rawLine, isError in
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { return }

            if isError {
                errLines.append(line)
            }

            if line.hasPrefix(progressPrefix) {
                let payload = String(line.dropFirst(progressPrefix.count))
                if let parsed = parseProgressTemplate(payload) {
                    onEvent(.state(.downloading))
                    onEvent(.progress(
                        fraction: parsed.fraction,
                        speed: parsed.speed,
                        eta: parsed.eta,
                        totalSize: parsed.totalSize
                    ))
                }
                return
            }

            if line.hasPrefix(filePrefix) {
                let path = String(line.dropFirst(filePrefix.count)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !path.isEmpty {
                    let fileURL = URL(fileURLWithPath: path)
                    fileTracker.set(fileURL)
                    onEvent(.outputFile(fileURL))
                }
                return
            }

            if line.contains("[Merger]") || line.contains("[ExtractAudio]") || line.contains("[EmbedThumbnail]") || line.contains("[Metadata]") || line.contains("[VideoRemuxer]") || line.contains("[Fixup") {
                onEvent(.state(.processing))
            }

            if let extracted = extractFilePath(from: line) {
                let fileURL = URL(fileURLWithPath: extracted)
                fileTracker.set(fileURL)
                onEvent(.outputFile(fileURL))
            }

            // Fallback regex for standard progress lines if template wasn't matched.
            if let fallback = parseStandardProgressLine(line) {
                onEvent(.state(.downloading))
                onEvent(.progress(
                    fraction: fallback.fraction,
                    speed: fallback.speed,
                    eta: fallback.eta,
                    totalSize: fallback.totalSize
                ))
            }
        }

        outPipe.fileHandleForReading.readabilityHandler = { fh in
            let data = fh.availableData
            guard !data.isEmpty else { return }
            let lines = lineBuffer.append(data, channel: .stdout)
            for line in lines { processLine(line, false) }
        }

        errPipe.fileHandleForReading.readabilityHandler = { fh in
            let data = fh.availableData
            guard !data.isEmpty else { return }
            let lines = lineBuffer.append(data, channel: .stderr)
            for line in lines { processLine(line, true) }
        }

        process.terminationHandler = { proc in
            outPipe.fileHandleForReading.readabilityHandler = nil
            errPipe.fileHandleForReading.readabilityHandler = nil

            let remOut = outPipe.fileHandleForReading.readDataToEndOfFile()
            if !remOut.isEmpty {
                for line in lineBuffer.append(remOut, channel: .stdout) {
                    processLine(line, false)
                }
            }
            for line in lineBuffer.flush(channel: .stdout) {
                processLine(line, false)
            }

            let remErr = errPipe.fileHandleForReading.readDataToEndOfFile()
            if !remErr.isEmpty {
                for line in lineBuffer.append(remErr, channel: .stderr) {
                    processLine(line, true)
                }
            }
            for line in lineBuffer.flush(channel: .stderr) {
                processLine(line, true)
            }

            if handle.wasCancelled {
                onEvent(.finished(success: false, errorMessage: nil))
                return
            }

            if proc.terminationStatus == 0 {
                if let url = fileTracker.get() {
                    onEvent(.outputFile(url))
                }
                onEvent(.finished(success: true, errorMessage: nil))
            } else {
                let rawErr = errLines.joined()
                let msg = cleanErrorMessage(from: rawErr)
                onEvent(.finished(success: false, errorMessage: msg))
            }
        }

        onEvent(.state(.preparing))
        try process.run()
        return handle
    }

    static func runToolCommand(
        executable: URL,
        arguments: [String],
        tools: ToolPaths,
        onOutput: @escaping @Sendable (String) -> Void
    ) async -> Int32 {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            process.environment = tools.environment()

            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe

            let buffer = LockedBuffer()
            pipe.fileHandleForReading.readabilityHandler = { fh in
                let data = fh.availableData
                guard !data.isEmpty else { return }
                for line in buffer.append(data, channel: .stdout) {
                    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        onOutput(trimmed)
                    }
                }
            }

            process.terminationHandler = { proc in
                pipe.fileHandleForReading.readabilityHandler = nil
                let rest = pipe.fileHandleForReading.readDataToEndOfFile()
                if !rest.isEmpty {
                    for line in buffer.append(rest, channel: .stdout) {
                        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { onOutput(trimmed) }
                    }
                }
                for line in buffer.flush(channel: .stdout) {
                    let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty { onOutput(trimmed) }
                }
                continuation.resume(returning: proc.terminationStatus)
            }

            do {
                try process.run()
            } catch {
                onOutput(error.localizedDescription)
                continuation.resume(returning: -1)
            }
        }
    }

    // MARK: - Arguments

    private static func buildDownloadArguments(
        urlString: String,
        options: DownloadOptions,
        tools: ToolPaths
    ) -> [String] {
        var args: [String] = [
            "--no-playlist",
            "--newline",
            "--no-color",
            "--no-warnings",
            "--progress",
            "--progress-template",
            "download:\(progressPrefix)%(progress.downloaded_bytes)s|%(progress.total_bytes)s|%(progress.total_bytes_estimate)s|%(progress._percent_str)s|%(progress._speed_str)s|%(progress._eta_str)s",
            "--print",
            "after_move:\(filePrefix)%(filepath)s",
            "-P", options.outputDirectory.path,
            "-o", "%(title).180B [%(id)s].%(ext)s"
        ]

        if let ffmpegDir = tools.ffmpegDirectory {
            args.append(contentsOf: ["--ffmpeg-location", ffmpegDir.path])
        }

        let formatSelector = options.quality.ytDlpFormatSelector(
            for: options.container,
            hasFFmpeg: tools.hasFFmpeg
        )
        args.append(contentsOf: ["-f", formatSelector])

        if options.quality.isAudioOnly {
            if tools.hasFFmpeg {
                args.append(contentsOf: [
                    "-x",
                    "--audio-format", options.audioFormat.ytDlpAudioFormat,
                    "--audio-quality", options.audioFormat.ytDlpAudioQuality
                ])
            }
        } else if tools.hasFFmpeg {
            switch options.container {
            case .mp4:
                args.append(contentsOf: ["-S", "res,ext:mp4:m4a", "--merge-output-format", "mp4"])
            case .mov:
                args.append(contentsOf: ["-S", "vcodec:h264,res,acodec:aac", "--merge-output-format", "mov", "--remux-video", "mov"])
            case .webm:
                args.append(contentsOf: ["-S", "res,ext:webm,vcodec:vp9,acodec:opus", "--merge-output-format", "webm/mkv", "--recode-video", "webm"])
            case .mkv:
                args.append(contentsOf: ["--merge-output-format", "mkv"])
            case .original:
                break
            }
        }

        if options.embedMetadata && tools.hasFFmpeg {
            args.append("--embed-metadata")
        }
        let supportsThumbnail = options.quality.isAudioOnly || options.container.supportsEmbeddedThumbnail
        if options.embedThumbnail && tools.hasFFmpeg && supportsThumbnail {
            args.append("--embed-thumbnail")
        }
        if options.downloadSubtitles {
            args.append(contentsOf: ["--write-subs", "--write-auto-subs", "--sub-langs", "en.*"])
            if tools.hasFFmpeg && !options.quality.isAudioOnly && options.container.supportsEmbeddedSubtitles {
                args.append("--embed-subs")
            }
        }
        if options.useBrowserCookies && !options.browserName.isEmpty {
            args.append(contentsOf: ["--cookies-from-browser", options.browserName])
        }

        return args
    }

    // MARK: - Parsing

    private struct ParsedProgress {
        let fraction: Double
        let speed: String?
        let eta: String?
        let totalSize: String?
    }

    private static func parseProgressTemplate(_ payload: String) -> ParsedProgress? {
        let parts = payload.split(separator: "|", omittingEmptySubsequences: false).map {
            String($0).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard parts.count >= 6 else { return nil }

        let downloaded = Double(parts[0])
        let total = Double(parts[1])
        let totalEstimate = Double(parts[2])
        let percentRaw = parts[3]
        let speedRaw = cleanField(parts[4])
        let etaRaw = cleanField(parts[5])

        var fraction: Double = 0
        if let downloaded, let effectiveTotal = (total ?? totalEstimate), effectiveTotal > 0 {
            fraction = min(max(downloaded / effectiveTotal, 0), 1)
        } else if let num = Double(percentRaw.replacingOccurrences(of: "%", with: "").trimmingCharacters(in: .whitespaces)) {
            fraction = min(max(num / 100.0, 0), 1)
        }

        let effectiveTotal = total ?? totalEstimate
        let formattedSize = effectiveTotal.flatMap { bytes -> String? in
            guard bytes > 0 else { return nil }
            return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
        }

        return ParsedProgress(
            fraction: fraction,
            speed: speedRaw,
            eta: etaRaw,
            totalSize: formattedSize
        )
    }

    private static func parseStandardProgressLine(_ line: String) -> ParsedProgress? {
        guard line.hasPrefix("[download]"), line.contains("%") else { return nil }
        guard let pctRange = line.range(of: #"\d+(?:\.\d+)?%"#, options: .regularExpression),
              let pct = Double(line[pctRange].dropLast()) else {
            return nil
        }

        var speed: String?
        if let speedRange = line.range(of: #"at\s+(\S+/s)"#, options: .regularExpression) {
            speed = String(line[speedRange]).replacingOccurrences(of: "at ", with: "").trimmingCharacters(in: .whitespaces)
        }

        var eta: String?
        if let etaRange = line.range(of: #"ETA\s+(\d{1,2}:\d{2}(?::\d{2})?)"#, options: .regularExpression) {
            eta = String(line[etaRange]).replacingOccurrences(of: "ETA ", with: "").trimmingCharacters(in: .whitespaces)
        }

        var size: String?
        if let sizeRange = line.range(of: #"of\s+(?:~\s*)?(\d+(?:\.\d+)?[KMGTP]i?B)"#, options: .regularExpression) {
            size = String(line[sizeRange])
                .replacingOccurrences(of: "of ", with: "")
                .replacingOccurrences(of: "~", with: "")
                .trimmingCharacters(in: .whitespaces)
        }

        return ParsedProgress(
            fraction: min(max(pct / 100.0, 0), 1),
            speed: speed,
            eta: eta,
            totalSize: size
        )
    }

    private static func extractFilePath(from line: String) -> String? {
        if let range = line.range(of: #"[Merger] Merging formats into ""#) {
            let rest = line[range.upperBound...]
            if let endQuote = rest.lastIndex(of: "\"") {
                return String(rest[..<endQuote])
            }
        }
        if let range = line.range(of: "[ExtractAudio] Destination: ") {
            return String(line[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        if let range = line.range(of: "[VideoRemuxer] Remuxing video from ") {
            let rest = line[range.upperBound...]
            if let toRange = rest.range(of: "; Destination: ") {
                return String(rest[toRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        return nil
    }

    private static func cleanField(_ raw: String) -> String? {
        let lower = raw.lowercased()
        if raw.isEmpty || lower == "na" || lower == "n/a" || lower == "none" || lower == "unknown" {
            return nil
        }
        return raw
    }

    static func cleanErrorMessage(from raw: String) -> String {
        let lines = raw
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        if let errorLine = lines.last(where: { $0.contains("ERROR:") }) {
            let stripped = errorLine
                .replacingOccurrences(of: "ERROR:", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if stripped.lowercased().contains("sign in to confirm") || stripped.lowercased().contains("login required") {
                return "This video requires sign-in. Try enabling browser cookies in Settings."
            }
            if stripped.lowercased().contains("private video") {
                return "This video is private and cannot be downloaded."
            }
            if stripped.lowercased().contains("video unavailable") {
                return "This video is unavailable or has been removed."
            }
            if stripped.lowercased().contains("unsupported url") {
                return "This link is not supported by yt-dlp."
            }
            return stripped
        }

        return lines.last ?? "Download failed. Please verify the link and try again."
    }

    private static func runCaptured(
        executable: URL,
        arguments: [String],
        environment: [String: String]
    ) async throws -> (Int32, String, String) {
        try await Task.detached(priority: .userInitiated) {
            let process = Process()
            process.executableURL = executable
            process.arguments = arguments
            process.environment = environment

            let outPipe = Pipe()
            let errPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = errPipe

            try process.run()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()

            let stdout = String(data: outData, encoding: .utf8) ?? ""
            let stderr = String(data: errData, encoding: .utf8) ?? ""
            return (process.terminationStatus, stdout, stderr)
        }.value
    }
}

// MARK: - Thread-safe helpers

private final class LockedBuffer: @unchecked Sendable {
    enum Channel { case stdout, stderr }
    private let lock = NSLock()
    private var stdoutBuf = Data()
    private var stderrBuf = Data()

    func append(_ data: Data, channel: Channel) -> [String] {
        guard !data.isEmpty else { return [] }
        lock.lock()
        defer { lock.unlock() }

        switch channel {
        case .stdout:
            return Self.extractLines(from: &stdoutBuf, appending: data)
        case .stderr:
            return Self.extractLines(from: &stderrBuf, appending: data)
        }
    }

    func flush(channel: Channel) -> [String] {
        lock.lock()
        defer { lock.unlock() }

        let remaining: Data
        switch channel {
        case .stdout:
            remaining = stdoutBuf
            stdoutBuf.removeAll(keepingCapacity: false)
        case .stderr:
            remaining = stderrBuf
            stderrBuf.removeAll(keepingCapacity: false)
        }
        return remaining.isEmpty ? [] : [String(decoding: remaining, as: UTF8.self)]
    }

    /// Buffers raw bytes per channel and splits only on ASCII CR/LF bytes (which can never
    /// appear inside a multi-byte UTF-8 sequence), decoding each line only once complete.
    private static func extractLines(from buf: inout Data, appending data: Data) -> [String] {
        let previousCount = buf.count
        buf.append(data)

        var lines: [String] = []
        var lineStart = buf.startIndex
        var index = buf.index(buf.startIndex, offsetBy: previousCount)
        while index < buf.endIndex {
            let byte = buf[index]
            if byte == 0x0A || byte == 0x0D {
                if index > lineStart {
                    lines.append(String(decoding: buf[lineStart..<index], as: UTF8.self))
                }
                index = buf.index(after: index)
                lineStart = index
            } else {
                index = buf.index(after: index)
            }
        }

        if lineStart == buf.endIndex {
            buf.removeAll(keepingCapacity: false)
        } else if lineStart > buf.startIndex {
            buf = Data(buf[lineStart...])
        }
        return lines
    }
}

private final class LockedLines: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []

    func append(_ line: String) {
        lock.lock()
        defer { lock.unlock() }
        lines.append(line)
        if lines.count > 80 {
            lines.removeFirst(lines.count - 80)
        }
    }

    func joined() -> String {
        lock.lock()
        defer { lock.unlock() }
        return lines.joined(separator: "\n")
    }
}

private final class LockedFileURL: @unchecked Sendable {
    private let lock = NSLock()
    private var url: URL?

    func set(_ newURL: URL) {
        lock.lock()
        defer { lock.unlock() }
        url = newURL
    }

    func get() -> URL? {
        lock.lock()
        defer { lock.unlock() }
        return url
    }
}
