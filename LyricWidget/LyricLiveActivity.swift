import ActivityKit
import SwiftUI
import WidgetKit

/// The Live Activity. On iOS 26 CarPlay shows Live Activities on the dashboard
/// using the "small" layout; the Lock Screen uses the full one.
struct LyricLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LyricsActivityAttributes.self) { context in
            LyricActivityView(state: context.state)
                .activityBackgroundTint(Color.black.opacity(0.8))
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(systemName: "music.note").foregroundColor(widgetAccent)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Text(context.state.title).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(context.state.lines.current).font(.headline).lineLimit(2)
                        Text(context.state.lines.next).font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                Image(systemName: "music.note").foregroundColor(widgetAccent)
            } compactTrailing: {
                Text(context.state.lines.current).font(.caption2).lineLimit(1).frame(maxWidth: 70)
            } minimal: {
                Image(systemName: "music.note").foregroundColor(widgetAccent)
            }
        }
        .supplementalActivityFamilies([.small, .medium])
    }
}

struct LyricActivityView: View {
    @Environment(\.activityFamily) private var family
    let state: LyricsActivityAttributes.ContentState

    var body: some View {
        if family == .small {
            // CarPlay dashboard (and Apple Watch): keep it big and short.
            VStack(alignment: .leading, spacing: 3) {
                Text(state.lines.current)
                    .font(.system(size: 16, weight: .heavy))
                    .lineLimit(2)
                    .minimumScaleFactor(0.7)
                if !state.lines.next.isEmpty {
                    Text(state.lines.next)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(10)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: "music.note").foregroundColor(widgetAccent)
                    Text(state.artist.isEmpty ? state.title : "\(state.title) · \(state.artist)").lineLimit(1)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)

                if !state.lines.previous.isEmpty {
                    Text(state.lines.previous).font(.subheadline.weight(.semibold))
                        .foregroundStyle(.tertiary).lineLimit(1)
                }
                Text(state.lines.current).font(.title3.weight(.heavy)).lineLimit(2).minimumScaleFactor(0.7)
                if !state.lines.next.isEmpty {
                    Text(state.lines.next).font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(16)
        }
    }
}
