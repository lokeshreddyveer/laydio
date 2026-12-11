import Foundation

struct PodcastChapter: Equatable, Identifiable, Sendable {
    var start: TimeInterval
    var title: String
    var id: TimeInterval { start }
}

struct PodcastTranscriptLine: Equatable, Identifiable, Sendable {
    var id: Int
    var start: TimeInterval?
    var text: String
}

/// Podcasting 2.0 side files: chapters (JSON) and transcripts (VTT, SRT or plain text).
enum PodcastExtras {
    static func parseChapters(_ data: Data) -> [PodcastChapter] {
        struct File: Decodable { struct C: Decodable { let startTime: Double; let title: String? }; let chapters: [C] }
        guard let f = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return f.chapters.compactMap { c in c.title.map { PodcastChapter(start: c.startTime, title: $0) } }.sorted { $0.start < $1.start }
    }

    static func parseTranscript(_ data: Data) -> [PodcastTranscriptLine] {
        let text = String(decoding: data, as: UTF8.self).replacingOccurrences(of: "\r\n", with: "\n")
        var out: [PodcastTranscriptLine] = []
        if text.contains("-->") {
            for block in text.components(separatedBy: "\n\n") {
                let lines = block.components(separatedBy: "\n")
                guard let i = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
                let start = time(String(lines[i].components(separatedBy: "-->")[0]))
                let body = lines[(i + 1)...].joined(separator: " ").trimmingCharacters(in: .whitespaces)
                if !body.isEmpty { out.append(PodcastTranscriptLine(id: out.count, start: start, text: PodcastParser.plain(body))) }
            }
        } else {
            for para in text.components(separatedBy: "\n\n") {
                let t = PodcastParser.plain(para).trimmingCharacters(in: .whitespacesAndNewlines)
                if !t.isEmpty { out.append(PodcastTranscriptLine(id: out.count, start: nil, text: t)) }
            }
        }
        return out
    }

    /// "00:01:02.500", "01:02,500" or "62.5".
    static func time(_ s: String) -> TimeInterval? {
        let parts = s.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".").split(separator: ":").compactMap { Double($0) }
        return parts.isEmpty ? nil : parts.reduce(0) { $0 * 60 + $1 }
    }
}
