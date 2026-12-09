import Foundation

/// One timed lyric line. `time` is seconds from the start of the song.
struct LyricLine: Codable, Hashable {
    var time: TimeInterval
    var text: String
}

/// Everything the home-screen / CarPlay widget needs to step through a song
/// on its own, without the app running. The app writes it, the widget reads it.
struct LyricSchedule: Codable {
    var title: String
    var artist: String
    var lines: [LyricLine]      // already shifted by the user's sync offset
    var songStart: Date         // wall-clock moment the song was at 0:00
    var duration: TimeInterval
    var isPlaying: Bool
    var pausedAt: TimeInterval  // position when paused (used when !isPlaying)
}

/// The three lines shown at any moment: the one before, the one being sung, the one after.
struct LyricWindow: Codable, Hashable {
    var previous: String
    var current: String
    var next: String
}

extension Array where Element == LyricLine {
    /// Index of the line being sung at `position` seconds, or nil before the first line.
    func index(at position: TimeInterval) -> Int? {
        var lo = 0, hi = count - 1, answer: Int? = nil
        while lo <= hi {
            let mid = (lo + hi) / 2
            if self[mid].time <= position { answer = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        return answer
    }

    func window(at index: Int?) -> LyricWindow {
        func text(_ i: Int) -> String {
            guard indices.contains(i) else { return "" }
            let t = self[i].text
            return t.isEmpty ? "♪" : t
        }
        guard let i = index else { return LyricWindow(previous: "", current: "♪", next: text(0)) }
        return LyricWindow(previous: text(i - 1), current: text(i), next: text(i + 1))
    }
}

enum LRC {
    /// Parses "[mm:ss.xx] words" lines. A line can carry several timestamps.
    static func parse(_ text: String) -> [LyricLine] {
        let stamp = try! NSRegularExpression(pattern: #"\[(\d+):(\d+(?:\.\d+)?)\]"#)
        var out: [LyricLine] = []
        for raw in text.components(separatedBy: .newlines) {
            let ns = raw as NSString
            let matches = stamp.matches(in: raw, range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { continue }
            let words = raw.replacingOccurrences(of: #"\[[^\]]*\]"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces)
            for m in matches {
                let minutes = Double(ns.substring(with: m.range(at: 1))) ?? 0
                let seconds = Double(ns.substring(with: m.range(at: 2))) ?? 0
                out.append(LyricLine(time: minutes * 60 + seconds, text: words))
            }
        }
        return out.sorted { $0.time < $1.time }
    }
}

/// Storage shared between the app and the widget (needs the App Group to be
/// kept when the app is installed; if it isn't, the widget just shows "Open Lyric Line").
enum SharedStore {
    static let appGroup = "group.com.lyricline.shared"
    private static let key = "schedule"

    static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    static func save(_ schedule: LyricSchedule?) {
        guard let d = defaults else { return }
        if let schedule, let data = try? JSONEncoder().encode(schedule) {
            d.set(data, forKey: key)
        } else {
            d.removeObject(forKey: key)
        }
    }

    static func load() -> LyricSchedule? {
        guard let data = defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(LyricSchedule.self, from: data)
    }
}
