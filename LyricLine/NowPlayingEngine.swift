import ActivityKit
import Foundation
import WidgetKit

/// The heart of the app: asks Spotify what's playing every few seconds,
/// fetches lyrics, works out which line is being sung, and pushes that to
/// the Live Activity (CarPlay dashboard / Lock Screen) and the widget.
@MainActor
final class NowPlayingEngine: ObservableObject {
    @Published private(set) var track: NowPlaying?
    @Published private(set) var lines: [LyricLine] = []     // as downloaded (before sync offset)
    @Published private(set) var plainLyrics: String?
    @Published private(set) var status = "Connecting…"
    @Published private(set) var currentIndex: Int?
    @Published private(set) var isPlaying = false
    @Published private(set) var isOffline = false

    /// Positive = show lyrics sooner. Tap + if words appear late.
    @Published var offset: Double {
        didSet { UserDefaults.standard.set(offset, forKey: "offset"); scheduleChanged() }
    }
    @Published var keepRunningInBackground: Bool {
        didSet { UserDefaults.standard.set(keepRunningInBackground, forKey: "keepRunning"); updateKeeper() }
    }
    @Published var showLiveActivity: Bool {
        didSet {
            UserDefaults.standard.set(showLiveActivity, forKey: "liveActivity")
            if showLiveActivity { lastPushed = nil; pushActivity() } else { endActivity() }
        }
    }

    let auth: SpotifyAuth
    private let keeper = BackgroundKeeper()
    private var pollTask: Task<Void, Never>?
    private var tickTask: Task<Void, Never>?
    private var lyricsTask: Task<Void, Never>?

    // Playback clock: position = basePosition + time since baseDate (while playing)
    private var basePosition: TimeInterval = 0
    private var baseDate = Date()

    private var activity: Activity<LyricsActivityAttributes>?
    private var lastPushed: LyricsActivityAttributes.ContentState?
    private var lastActivityRequest = Date.distantPast

    init(auth: SpotifyAuth) {
        self.auth = auth
        let d = UserDefaults.standard
        offset = d.double(forKey: "offset")
        keepRunningInBackground = d.object(forKey: "keepRunning") as? Bool ?? true
        showLiveActivity = d.object(forKey: "liveActivity") as? Bool ?? true
        activity = Activity<LyricsActivityAttributes>.activities.first
    }

    var position: TimeInterval {
        basePosition + (isPlaying ? Date().timeIntervalSince(baseDate) : 0)
    }

    /// Lyric lines with the sync offset applied.
    var shiftedLines: [LyricLine] {
        offset == 0 ? lines : lines.map { LyricLine(time: $0.time - offset, text: $0.text) }
    }

    // MARK: Start / stop

    func start() {
        guard pollTask == nil else { return }
        pollTask = Task { [weak self] in await self?.pollLoop() }
        tickTask = Task { [weak self] in await self?.tickLoop() }
        updateKeeper()
    }

    func stop() {
        pollTask?.cancel(); pollTask = nil
        tickTask?.cancel(); tickTask = nil
        lyricsTask?.cancel(); lyricsTask = nil
        keeper.stop()
        endActivity()
        clearTrack()
        SharedStore.save(nil)
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Live Activities can only be started while the app is open, so try again whenever it comes forward.
    func appBecameActive() {
        lastActivityRequest = .distantPast
        lastPushed = nil
        pushActivity()
    }

    private func updateKeeper() {
        if keepRunningInBackground && pollTask != nil { try? keeper.start() } else { keeper.stop() }
    }

    // MARK: Loops

    private func pollLoop() async {
        while !Task.isCancelled {
            var wait: Double = 3
            do {
                switch try await SpotifyAPI.currentlyPlaying(auth: auth) {
                case .nothing(let message):
                    handleNothing(message); wait = 5
                case .track(let now):
                    handle(now); wait = now.isPlaying ? 2.5 : 5
                }
                isOffline = false
            } catch SpotifyAPI.APIError.rateLimited {
                wait = 15
            } catch SpotifyAPI.APIError.forbidden {
                status = "Spotify said no (403). In the Spotify dashboard, open your app → User Management and add your Spotify account's email."
                wait = 15
            } catch SpotifyAuth.AuthError.loggedOut {
                stop()
                return
            } catch {
                isOffline = true
                wait = 6
            }
            try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
        }
    }

    private func tickLoop() async {
        while !Task.isCancelled {
            if track != nil, !lines.isEmpty {
                let idx = shiftedLines.index(at: position)
                if idx != currentIndex { currentIndex = idx }
            }
            pushActivity()
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
    }

    // MARK: Spotify updates

    private func handle(_ now: NowPlaying) {
        let isNewSong = track?.trackID != now.trackID
        track = now

        // Only move our clock if Spotify disagrees by more than a moment (seek, pause, skip),
        // so the highlight doesn't jitter every poll.
        let fresh = now.progress + (now.isPlaying ? Date().timeIntervalSince(now.fetchedAt) : 0)
        let jumped = isNewSong || isPlaying != now.isPlaying || abs(position - fresh) > 0.6
        if jumped {
            basePosition = now.progress
            baseDate = now.fetchedAt
            isPlaying = now.isPlaying
        }

        if isNewSong { loadLyrics(for: now) } else if jumped { scheduleChanged() }
    }

    private func handleNothing(_ message: String) {
        if track != nil { clearTrack(); scheduleChanged() }
        isPlaying = false
        status = message
    }

    private func clearTrack() {
        lyricsTask?.cancel()
        track = nil
        lines = []
        plainLyrics = nil
        currentIndex = nil
    }

    private func loadLyrics(for song: NowPlaying) {
        lyricsTask?.cancel()
        lines = []
        plainLyrics = nil
        currentIndex = nil
        status = "Finding lyrics…"
        scheduleChanged()

        lyricsTask = Task { [weak self] in
            do {
                let result = try await LyricsService.shared.lyrics(for: song)
                guard let self, !Task.isCancelled, self.track?.trackID == song.trackID else { return }
                if result.instrumental {
                    self.status = "Instrumental ♪"
                } else if let synced = result.synced, !synced.isEmpty {
                    self.lines = synced
                    self.status = ""
                } else if let plain = result.plain, !plain.isEmpty {
                    self.plainLyrics = plain
                    self.status = "These lyrics aren't synced"
                } else {
                    self.status = "No lyrics found for this song"
                }
                self.scheduleChanged()
            } catch {
                guard let self, !Task.isCancelled, self.track?.trackID == song.trackID else { return }
                self.status = "Couldn't reach the lyrics service. Retrying…"
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                if !Task.isCancelled, self.track?.trackID == song.trackID { self.loadLyrics(for: song) }
            }
        }
    }

    // MARK: Widget

    /// Hands the widget a full timetable for the song so it can step through
    /// the lines on its own, then asks iOS to redraw it.
    private func scheduleChanged() {
        lastPushed = nil
        guard let t = track else {
            SharedStore.save(nil)
            WidgetCenter.shared.reloadAllTimelines()
            return
        }
        let timed = shiftedLines
        let schedule = LyricSchedule(
            title: t.title,
            artist: t.artists.joined(separator: ", "),
            lines: timed.isEmpty ? [LyricLine(time: 0, text: status.isEmpty ? "♪" : status)] : timed,
            songStart: Date().addingTimeInterval(-position),
            duration: t.duration,
            isPlaying: isPlaying,
            pausedAt: position
        )
        SharedStore.save(schedule)
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: Live Activity

    private func activityState() -> LyricsActivityAttributes.ContentState {
        guard let t = track else {
            return .init(title: "Lyric Line", artist: "",
                         lines: LyricWindow(previous: "", current: status, next: ""), isPlaying: false)
        }
        let window = lines.isEmpty
            ? LyricWindow(previous: "", current: status.isEmpty ? "♪" : status, next: "")
            : shiftedLines.window(at: currentIndex)
        return .init(title: t.title, artist: t.artists.joined(separator: ", "), lines: window, isPlaying: isPlaying)
    }

    private func pushActivity() {
        guard showLiveActivity, pollTask != nil else { return }
        let state = activityState()
        guard state != lastPushed else { return }

        let content = ActivityContent(state: state, staleDate: nil)
        if let a = activity, a.activityState == .active {
            lastPushed = state
            Task { await a.update(content) }
            return
        }

        // Starting one only works while the app is open; don't hammer it from the background.
        guard ActivityAuthorizationInfo().areActivitiesEnabled,
              Date().timeIntervalSince(lastActivityRequest) > 10 else { return }
        lastActivityRequest = Date()
        do {
            activity = try Activity.request(attributes: .init(startedAt: Date()), content: content, pushType: nil)
            lastPushed = state
        } catch {
            activity = nil
        }
    }

    private func endActivity() {
        let all = Activity<LyricsActivityAttributes>.activities
        activity = nil
        lastPushed = nil
        Task { for a in all { await a.end(nil, dismissalPolicy: .immediate) } }
    }
}
