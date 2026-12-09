import SwiftUI
import WidgetKit

let widgetAccent = Color(red: 0.75, green: 0.52, blue: 0.99)

@main
struct LyricWidgetBundle: WidgetBundle {
    var body: some Widget {
        LyricWidget()        // home screen / CarPlay widget
        LyricLiveActivity()  // Live Activity: CarPlay dashboard, Lock Screen, Dynamic Island
    }
}

// MARK: - Timeline

struct LyricEntry: TimelineEntry {
    let date: Date
    let title: String
    let lines: LyricWindow

    static func idle(_ date: Date) -> LyricEntry {
        LyricEntry(date: date, title: "Lyric Line",
                   lines: LyricWindow(previous: "", current: "Play something on Spotify", next: ""))
    }

    static let sample = LyricEntry(date: Date(), title: "Demo Song",
                                   lines: LyricWindow(previous: "The line before", current: "The line being sung", next: "The line coming up"))
}

/// Builds one entry per lyric line, timed to when it's sung, so the widget
/// steps through the song by itself. The app rebuilds it on skip, seek or pause.
struct LyricProvider: TimelineProvider {
    func placeholder(in context: Context) -> LyricEntry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (LyricEntry) -> Void) {
        if context.isPreview { completion(.sample); return }
        completion(makeTimeline(now: Date()).first ?? .idle(Date()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<LyricEntry>) -> Void) {
        completion(Timeline(entries: makeTimeline(now: Date()), policy: .never))
    }

    private func makeTimeline(now: Date) -> [LyricEntry] {
        guard let s = SharedStore.load(), !s.lines.isEmpty else { return [.idle(now)] }

        if !s.isPlaying {
            return [LyricEntry(date: now, title: s.title, lines: s.lines.window(at: s.lines.index(at: s.pausedAt)))]
        }

        let songEnd = s.songStart.addingTimeInterval(s.duration)
        if now > songEnd.addingTimeInterval(5) { return [.idle(now)] }

        let position = now.timeIntervalSince(s.songStart)
        let currentIdx = s.lines.index(at: position)
        var entries = [LyricEntry(date: now, title: s.title, lines: s.lines.window(at: currentIdx))]

        var i = (currentIdx ?? -1) + 1
        while i < s.lines.count && entries.count < 250 {
            let when = s.songStart.addingTimeInterval(s.lines[i].time)
            if when > now && when < songEnd {
                entries.append(LyricEntry(date: when, title: s.title, lines: s.lines.window(at: i)))
            }
            i += 1
        }
        // A few seconds after the song should have ended, stop showing stale lyrics.
        entries.append(LyricEntry(date: songEnd.addingTimeInterval(5), title: s.title,
                                  lines: LyricWindow(previous: "", current: "♪", next: "")))
        return entries
    }
}

// MARK: - Widget

struct LyricWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LyricWidget", provider: LyricProvider()) { entry in
            LyricWidgetView(entry: entry)
                .containerBackground(for: .widget) {
                    LinearGradient(colors: [Color(red: 0.12, green: 0.07, blue: 0.2), .black],
                                   startPoint: .topLeading, endPoint: .bottomTrailing)
                }
        }
        .configurationDisplayName("Lyrics")
        .description("The line being sung on Spotify right now.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

struct LyricWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: LyricEntry

    var body: some View {
        if family == .accessoryRectangular {
            VStack(alignment: .leading, spacing: 1) {
                Text(entry.lines.current).font(.headline).lineLimit(2)
                if !entry.lines.next.isEmpty {
                    Text(entry.lines.next).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 4) {
                    Image(systemName: "music.note").foregroundColor(widgetAccent)
                    Text(entry.title).lineLimit(1)
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)

                Spacer(minLength: 0)

                Text(entry.lines.current)
                    .font(.system(size: family == .systemSmall ? 19 : 24, weight: .heavy))
                    .foregroundColor(.white)
                    .lineLimit(3)
                    .minimumScaleFactor(0.6)

                if !entry.lines.next.isEmpty {
                    Text(entry.lines.next)
                        .font(.system(size: family == .systemSmall ? 13 : 15, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(family == .systemSmall ? 1 : 2)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}
