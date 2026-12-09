import SwiftUI
import UIKit

private let accent = Color(red: 0.75, green: 0.52, blue: 0.99)

struct ContentView: View {
    @EnvironmentObject var auth: SpotifyAuth
    @EnvironmentObject var engine: NowPlayingEngine

    var body: some View {
        Group {
            if auth.isLoggedIn { PlayerView() } else { SetupView() }
        }
        .task(id: auth.isLoggedIn) {
            if auth.isLoggedIn { engine.start() } else { engine.stop() }
        }
    }
}

// MARK: - First-run setup

struct SetupView: View {
    @EnvironmentObject var auth: SpotifyAuth
    @State private var clientID = ""
    @State private var error: String?
    @State private var busy = false
    @State private var copied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                (Text("Lyric ") + Text("Line").foregroundColor(accent))
                    .font(.system(size: 36, weight: .heavy))
                Text("Synced lyrics for what you're playing on Spotify, on your CarPlay dashboard.")
                    .foregroundStyle(.secondary)

                Text("One-time setup").font(.headline).padding(.top, 8)
                step(1, "Go to developer.spotify.com/dashboard and log in.")
                step(2, "Tap Create app. Any name works. Under \"Which API/SDKs\", tick Web API.")
                step(3, "Under Redirect URIs, add exactly:")

                HStack {
                    Text(SpotifyAuth.redirectURI)
                        .font(.system(.body, design: .monospaced))
                        .foregroundColor(accent)
                    Spacer()
                    Button(copied ? "Copied" : "Copy") {
                        UIPasteboard.general.string = SpotifyAuth.redirectURI
                        copied = true
                    }
                }
                .padding(12)
                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))

                step(4, "Save, open the app's Settings, and copy its Client ID here:")

                TextField("Client ID (32 letters and numbers)", text: $clientID)
                    .font(.system(.body, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(12)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))

                if let error {
                    Text(error).foregroundColor(.pink).fontWeight(.semibold)
                }

                Button {
                    Task {
                        busy = true; error = nil
                        auth.clientID = clientID
                        do { try await auth.logIn() } catch { self.error = error.localizedDescription }
                        busy = false
                    }
                } label: {
                    Text(busy ? "Connecting…" : "Connect Spotify")
                        .fontWeight(.bold)
                        .frame(maxWidth: .infinity)
                        .padding(14)
                        .background(accent, in: Capsule())
                        .foregroundColor(.black)
                }
                .disabled(busy)

                Text("Please don't read lyrics while you're driving.")
                    .font(.footnote).foregroundStyle(.secondary).padding(.top, 8)
            }
            .padding(22)
        }
        .onAppear { clientID = auth.clientID }
    }

    private func step(_ n: Int, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)").fontWeight(.bold).foregroundColor(accent)
            Text(text)
        }
    }
}

// MARK: - Lyrics screen

struct PlayerView: View {
    @EnvironmentObject var auth: SpotifyAuth
    @EnvironmentObject var engine: NowPlayingEngine
    @AppStorage("fontSize") private var fontSize: Double = 30

    var body: some View {
        ZStack {
            background
            VStack(spacing: 0) {
                header
                lyrics
                controls
            }
        }
    }

    private var background: some View {
        ZStack {
            Color.black
            AsyncImage(url: engine.track?.artURL) { image in
                image.resizable().scaledToFill()
            } placeholder: { Color.clear }
            .blur(radius: 60)
            .opacity(0.45)
        }
        .ignoresSafeArea()
    }

    private var header: some View {
        HStack(spacing: 12) {
            AsyncImage(url: engine.track?.artURL) { image in
                image.resizable().scaledToFill()
            } placeholder: { Color.white.opacity(0.1) }
            .frame(width: 48, height: 48)
            .clipShape(RoundedRectangle(cornerRadius: 8))

            VStack(alignment: .leading, spacing: 2) {
                Text(engine.track?.title ?? "Nothing playing").font(.headline).lineLimit(1)
                Text(engine.track?.artists.joined(separator: ", ") ?? "").font(.subheadline)
                    .foregroundStyle(.secondary).lineLimit(1)
                if engine.isOffline {
                    Text("Offline, retrying…").font(.caption).foregroundColor(.yellow)
                }
            }
            Spacer()
            settingsMenu
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }

    private var settingsMenu: some View {
        Menu {
            Toggle("Show on CarPlay & Lock Screen", isOn: $engine.showLiveActivity)
            Toggle("Keep running in background", isOn: $engine.keepRunningInBackground)
            Button("Log out of Spotify", role: .destructive) { auth.logOut() }
        } label: {
            Image(systemName: "gearshape.fill").font(.title3).padding(10)
                .background(Color.white.opacity(0.12), in: Circle())
        }
    }

    @ViewBuilder
    private var lyrics: some View {
        if !engine.lines.isEmpty {
            ScrollViewReader { proxy in
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: fontSize * 0.55) {
                        Color.clear.frame(height: 160)
                        ForEach(Array(engine.lines.enumerated()), id: \.offset) { i, line in
                            Text(line.text.isEmpty ? "♪ ♪ ♪" : line.text)
                                .font(.system(size: fontSize, weight: .heavy))
                                .opacity(i == engine.currentIndex ? 1 : (i < (engine.currentIndex ?? -1) ? 0.25 : 0.38))
                                .scaleEffect(i == engine.currentIndex ? 1.03 : 1, anchor: .leading)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(i)
                        }
                        Color.clear.frame(height: 300)
                    }
                    .padding(.horizontal, 24)
                    .animation(.easeOut(duration: 0.3), value: engine.currentIndex)
                }
                .onChange(of: engine.currentIndex) { _, i in
                    withAnimation(.easeInOut(duration: 0.45)) {
                        proxy.scrollTo(i ?? 0, anchor: UnitPoint(x: 0, y: 0.38))
                    }
                }
            }
        } else if let plain = engine.plainLyrics {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Not synced, so these won't follow along.").font(.footnote).foregroundStyle(.secondary)
                    Text(plain).font(.system(size: fontSize * 0.75, weight: .bold))
                }
                .padding(24)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(spacing: 16) {
                Spacer()
                Text(engine.status).font(.title2.bold()).multilineTextAlignment(.center).foregroundStyle(.secondary)
                if engine.track == nil, let url = URL(string: "spotify:") {
                    Link("Open Spotify", destination: url)
                        .padding(.horizontal, 18).padding(.vertical, 10)
                        .background(Color.white.opacity(0.12), in: Capsule())
                }
                Spacer()
            }
            .padding(30)
            .frame(maxWidth: .infinity)
        }
    }

    private var controls: some View {
        HStack {
            pill("A−") { fontSize = max(18, fontSize - 3) }
            pill("A+") { fontSize = min(60, fontSize + 3) }
            Spacer()
            pill("−") { engine.offset = ((engine.offset - 0.5) * 10).rounded() / 10 }
            pill(String(format: "Sync %@%.1fs", engine.offset > 0 ? "+" : "", engine.offset)) { engine.offset = 0 }
                .monospacedDigit()
            pill("+") { engine.offset = ((engine.offset + 0.5) * 10).rounded() / 10 }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private func pill(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 13).padding(.vertical, 9)
                .background(Color.black.opacity(0.35), in: Capsule())
                .foregroundColor(.white)
        }
    }
}
