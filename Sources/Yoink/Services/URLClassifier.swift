import Foundation

enum URLClassifier {
    static func extractValidURL(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        // Direct URL check
        if let candidate = validate(trimmed) {
            return candidate
        }

        // If the pasted text contains extra words around a URL, grab the first http(s) token.
        let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        if let match = detector?.firstMatch(in: trimmed, options: [], range: range),
           let url = match.url,
           let candidate = validate(url.absoluteString) {
            return candidate
        }

        // Handle bare domains like youtube.com/watch?v=...
        if !trimmed.contains(" "), trimmed.contains("."), !trimmed.contains("://") {
            return validate("https://\(trimmed)")
        }

        return nil
    }

    static func classify(_ urlString: String) -> VideoPlatform {
        guard let url = URL(string: urlString),
              let host = url.host?.lowercased() else {
            return .other
        }

        if host.contains("youtube.com") || host.contains("youtu.be") || host.contains("youtube-nocookie.com") {
            return .youtube
        }
        if host.contains("tiktok.com") {
            return .tiktok
        }
        if host.contains("instagram.com") || host.contains("instagr.am") {
            return .instagram
        }
        if host == "x.com" || host.hasSuffix(".x.com") || host.contains("twitter.com") || host.contains("t.co") {
            return .twitter
        }
        if host.contains("reddit.com") || host.contains("redd.it") {
            return .reddit
        }
        if host.contains("vimeo.com") {
            return .vimeo
        }
        if host.contains("twitch.tv") {
            return .twitch
        }
        if host.contains("facebook.com") || host.contains("fb.watch") || host.contains("fb.com") {
            return .facebook
        }
        if host.contains("threads.net") || host.contains("threads.com") {
            return .threads
        }
        return .other
    }

    private static func validate(_ candidate: String) -> String? {
        guard let components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host,
              !host.isEmpty,
              host.contains(".") else {
            return nil
        }
        return components.url?.absoluteString
    }
}
