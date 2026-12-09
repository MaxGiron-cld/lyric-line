import ActivityKit
import Foundation

/// The Live Activity's data. iOS 26 shows Live Activities on the CarPlay dashboard,
/// and the app can update it every time the sung line changes.
struct LyricsActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var artist: String
        var lines: LyricWindow
        var isPlaying: Bool
    }

    var startedAt: Date
}
