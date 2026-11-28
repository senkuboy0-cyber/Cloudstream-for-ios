import Foundation

/// Subtitle cue — one subtitle entry with start/end times in seconds.
struct SubtitleCue: Identifiable, Equatable {
    let start: Double
    let end: Double
    let text: String
    var id: String { "\(start)-\(end)-\(text)" }

    func contains(time: Double) -> Bool {
        time >= start && time <= end
    }
}

/// SRT / WebVTT parser (equivalent of ExoPlayer's SubripParser in the
/// Android player) plus support for `data:` URIs used by providers.
enum SubtitleParser {
    static func load(from urlString: String, headers: [String: String], completion: @escaping ([SubtitleCue]) -> Void) {
        // data:text/vtt;base64,... or data:...,<plain>
        if urlString.lowercased().hasPrefix("data:") {
            let cues = parseDataUri(urlString)
            completion(cues)
            return
        }

        guard let url = URL(string: urlString) else {
            completion([])
            return
        }

        var request = URLRequest(url: url)
        headers.forEach { key, value in
            request.setValue(value, forHTTPHeaderField: key)
        }
        request.timeoutInterval = 20

        URLSession.shared.dataTask(with: request) { data, _, error in
            if let error {
                print("Subtitle download failed: \(error.localizedDescription)")
                DispatchQueue.main.async { completion([]) }
                return
            }
            guard let data, let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            let cues = parse(text)
            DispatchQueue.main.async { completion(cues) }
        }.resume()
    }

    static func parseDataUri(_ uri: String) -> [SubtitleCue] {
        guard let schemeRange = uri.range(of: "data:") else { return [] }
        let content = String(uri[schemeRange.upperBound...])

        if content.lowercased().hasPrefix("base64,") {
            let encoded = String(content.dropFirst("base64,".count))
            if let data = Data(base64Encoded: encoded),
               let text = String(data: data, encoding: .utf8) {
                return parse(text)
            }
            return []
        }

        // Plain (possibly URL-encoded) text.
        if let commaIndex = content.firstIndex(of: ",") {
            let payload = String(content[content.index(after: commaIndex)...])
            if let decoded = payload.removingPercentEncoding {
                return parse(decoded)
            }
            return parse(payload)
        }
        return []
    }

    /// Parses SRT or WebVTT content.
    static func parse(_ text: String) -> [SubtitleCue] {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let blocks = normalized.components(separatedBy: "\n\n")
        var cues: [SubtitleCue] = []

        for block in blocks {
            let lines = block.split(separator: "\n", omittingEmptySubsequences: true)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty }
            guard lines.count >= 2 else { continue }

            var timeLineIndex = 0
            // Skip SRT numbering lines ("1", "2", ...).
            if Int(lines[0]) != nil && lines.count >= 3 {
                timeLineIndex = 1
            }
            guard timeLineIndex < lines.count else { continue }

            let timeLine = lines[timeLineIndex]
            let textLines = Array(lines[(timeLineIndex + 1)...])
            guard textLines.count > 0 else { continue }

            let timeComponents = timeLine.components(separatedBy: "-->")
            guard timeComponents.count == 2 else { continue }

            let start = parseTimestamp(timeComponents[0].trimmingCharacters(in: .whitespaces))
            let endText = timeComponents[1].trimmingCharacters(in: .whitespaces)
            // VTT cue settings may follow the end timestamp.
            let endRaw = endText.components(separatedBy: " ").first ?? endText
            let end = parseTimestamp(endRaw)

            guard let start, let end else { continue }

            // Strip basic HTML tags from subtitle text.
            let text = textLines
                .joined(separator: "\n")
                .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)

            if !text.isEmpty {
                cues.append(SubtitleCue(start: start, end: end, text: text))
            }
        }

        return cues.sorted { $0.start < $1.start }
    }

    /// Accepts 00:00:01,000 (SRT), 00:00:01.000 (VTT), 00:01.000 (VTT).
    static func parseTimestamp(_ raw: String) -> Double? {
        let parts = raw.split(separator: ":").map { String($0) }
        var seconds = 0.0
        for part in parts {
            let cleaned = part.replacingOccurrences(of: ",", with: ".")
            guard let value = Double(cleaned) else { return nil }
            seconds = seconds * 60 + value
        }
        return seconds
    }
}
