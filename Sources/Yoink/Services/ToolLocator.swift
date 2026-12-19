import Foundation

struct ToolPaths: Equatable, Sendable {
    let ytDlp: URL?
    let ffmpeg: URL?
    let brew: URL?
    let jsRuntime: URL?

    var hasYtDlp: Bool { ytDlp != nil }
    var hasFFmpeg: Bool { ffmpeg != nil }
    var hasBrew: Bool { brew != nil }

    var ffmpegDirectory: URL? {
        ffmpeg?.deletingLastPathComponent()
    }

    /// Builds a PATH string that includes standard macOS tool locations so GUI-launched
    /// subprocesses can always find ffmpeg, ffprobe, deno, node, and python.
    func environment() -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        var searchDirs = ToolLocator.standardSearchDirectories.map(\.path)
        for url in [ytDlp, ffmpeg, brew, jsRuntime].compactMap({ $0 }) {
            let dir = url.deletingLastPathComponent().path
            if !searchDirs.contains(dir) {
                searchDirs.insert(dir, at: 0)
            }
        }
        if let existing = env["PATH"], !existing.isEmpty {
            for part in existing.split(separator: ":").map(String.init) where !searchDirs.contains(part) {
                searchDirs.append(part)
            }
        }
        env["PATH"] = searchDirs.joined(separator: ":")
        env["PYTHONUNBUFFERED"] = "1"
        return env
    }
}

enum ToolLocator {
    static var standardSearchDirectories: [URL] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        var dirs: [URL] = [
            URL(fileURLWithPath: "/opt/homebrew/bin", isDirectory: true),
            URL(fileURLWithPath: "/usr/local/bin", isDirectory: true),
            home.appendingPathComponent(".local/bin", isDirectory: true),
            home.appendingPathComponent(".deno/bin", isDirectory: true),
            URL(fileURLWithPath: "/opt/local/bin", isDirectory: true),
            URL(fileURLWithPath: "/usr/bin", isDirectory: true),
            URL(fileURLWithPath: "/bin", isDirectory: true)
        ]
        if let appSupport {
            dirs.insert(appSupport.appendingPathComponent("Yoink/bin", isDirectory: true), at: 0)
        }
        return dirs
    }

    static func locateAll(customYtDlpPath: String = "", customFFmpegPath: String = "") -> ToolPaths {
        let ytDlp = findExecutable(named: "yt-dlp", customPath: customYtDlpPath)
        let ffmpeg = findExecutable(named: "ffmpeg", customPath: customFFmpegPath)
        let brew = findExecutable(named: "brew", customPath: "")
        let jsRuntime = findExecutable(named: "deno", customPath: "") ?? findExecutable(named: "node", customPath: "")
        return ToolPaths(ytDlp: ytDlp, ffmpeg: ffmpeg, brew: brew, jsRuntime: jsRuntime)
    }

    static func findExecutable(named name: String, customPath: String) -> URL? {
        let fm = FileManager.default
        let trimmedCustom = customPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCustom.isEmpty {
            let expanded = (trimmedCustom as NSString).expandingTildeInPath
            if fm.isExecutableFile(atPath: expanded) {
                return URL(fileURLWithPath: expanded)
            }
        }

        var dirs = standardSearchDirectories
        if let envPath = ProcessInfo.processInfo.environment["PATH"] {
            for part in envPath.split(separator: ":").map(String.init) where !part.isEmpty {
                let url = URL(fileURLWithPath: part, isDirectory: true)
                if !dirs.contains(url) {
                    dirs.append(url)
                }
            }
        }

        for dir in dirs {
            let candidate = dir.appendingPathComponent(name)
            if fm.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    static func readVersion(of executable: URL, arguments: [String] = ["--version"]) async -> String? {
        await Task.detached(priority: .utility) {
            let process = Process()
            let pipe = Pipe()
            process.executableURL = executable
            process.arguments = arguments
            process.standardOutput = pipe
            process.standardError = pipe
            process.environment = locateAll().environment()
            do {
                try process.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                guard process.terminationStatus == 0,
                      let text = String(data: data, encoding: .utf8) else {
                    return nil
                }
                return text
                    .split(whereSeparator: \.isNewline)
                    .first
                    .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            } catch {
                return nil
            }
        }.value
    }
}
