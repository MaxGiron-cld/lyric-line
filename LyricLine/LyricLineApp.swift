import SwiftUI

@main
struct LyricLineApp: App {
    @StateObject private var auth: SpotifyAuth
    @StateObject private var engine: NowPlayingEngine
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let auth = SpotifyAuth()
        _auth = StateObject(wrappedValue: auth)
        _engine = StateObject(wrappedValue: NowPlayingEngine(auth: auth))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(auth)
                .environmentObject(engine)
                .preferredColorScheme(.dark)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { engine.appBecameActive() }
        }
    }
}
