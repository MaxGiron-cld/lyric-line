import AuthenticationServices
import CryptoKit
import Foundation
import Security
import UIKit

/// Spotify login using PKCE: no server and no client secret needed.
/// You paste your own app's Client ID from developer.spotify.com into the app.
@MainActor
final class SpotifyAuth: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    static let redirectURI = "lyricline://callback"
    static let scopes = "user-read-currently-playing user-read-playback-state"
    private static let tokenURL = URL(string: "https://accounts.spotify.com/api/token")!

    enum AuthError: LocalizedError {
        case badClientID, cancelled, badCallback, spotify(String), tokenRequestFailed(Int), loggedOut

        var errorDescription: String? {
            switch self {
            case .badClientID: return "That doesn't look like a Client ID. It should be 32 letters and numbers."
            case .cancelled: return "Login was cancelled."
            case .badCallback: return "Login got interrupted. Try again."
            case .spotify(let e): return "Spotify said: \(e)"
            case .tokenRequestFailed(let s): return "Couldn't finish logging in (error \(s)). Check the Client ID and that the Redirect URI is exactly \(SpotifyAuth.redirectURI)."
            case .loggedOut: return "Your Spotify login expired. Connect again."
            }
        }
    }

    @Published private(set) var isLoggedIn = false

    var clientID: String {
        get { UserDefaults.standard.string(forKey: "spotifyClientID") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "spotifyClientID") }
    }

    private var accessToken: String?
    private var expiresAt = Date.distantPast
    private var refreshTask: Task<String, Error>?
    private var webSession: ASWebAuthenticationSession?

    override init() {
        super.init()
        isLoggedIn = Keychain.get("refreshToken") != nil
    }

    // MARK: Log in / out

    func logIn() async throws {
        let id = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard id.range(of: "^[0-9a-fA-F]{32}$", options: .regularExpression) != nil else { throw AuthError.badClientID }
        clientID = id

        let verifier = Self.randomString(64)
        let state = Self.randomString(16)
        var c = URLComponents(string: "https://accounts.spotify.com/authorize")!
        c.queryItems = [
            .init(name: "client_id", value: id),
            .init(name: "response_type", value: "code"),
            .init(name: "redirect_uri", value: Self.redirectURI),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "code_challenge", value: Self.challenge(for: verifier)),
            .init(name: "scope", value: Self.scopes),
            .init(name: "state", value: state),
        ]

        let callback: URL = try await withCheckedThrowingContinuation { cont in
            let s = ASWebAuthenticationSession(url: c.url!, callbackURLScheme: "lyricline") { url, error in
                if let url {
                    cont.resume(returning: url)
                } else if let e = error as? ASWebAuthenticationSessionError, e.code == .canceledLogin {
                    cont.resume(throwing: AuthError.cancelled)
                } else {
                    cont.resume(throwing: error ?? AuthError.badCallback)
                }
            }
            s.presentationContextProvider = self
            webSession = s
            s.start()
        }
        webSession = nil

        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        if let err = value("error") { throw err == "access_denied" ? AuthError.cancelled : AuthError.spotify(err) }
        guard value("state") == state, let code = value("code") else { throw AuthError.badCallback }

        try await requestToken([
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI,
            "client_id": id,
            "code_verifier": verifier,
        ])
        isLoggedIn = true
    }

    func logOut() {
        Keychain.delete("refreshToken")
        accessToken = nil
        expiresAt = .distantPast
        isLoggedIn = false
    }

    // MARK: Tokens

    /// A working access token, refreshing it when it's about to expire.
    func validAccessToken(forceRefresh: Bool = false) async throws -> String {
        if !forceRefresh, let t = accessToken, Date() < expiresAt { return t }
        if let running = refreshTask { return try await running.value }

        let task = Task { () throws -> String in
            guard let refresh = Keychain.get("refreshToken") else { throw AuthError.loggedOut }
            do {
                try await requestToken([
                    "grant_type": "refresh_token",
                    "refresh_token": refresh,
                    "client_id": clientID,
                ])
            } catch AuthError.tokenRequestFailed(let status) where status == 400 || status == 401 {
                logOut()
                throw AuthError.loggedOut
            }
            guard let t = accessToken else { throw AuthError.loggedOut }
            return t
        }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }

    private func requestToken(_ params: [String: String]) async throws {
        var req = URLRequest(url: Self.tokenURL)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = Self.formEncode(params).data(using: .utf8)

        let (data, response) = try await URLSession.shared.data(for: req)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw AuthError.tokenRequestFailed(status) }

        struct TokenResponse: Decodable {
            let access_token: String
            let expires_in: Double
            let refresh_token: String?
        }
        let t = try JSONDecoder().decode(TokenResponse.self, from: data)
        accessToken = t.access_token
        expiresAt = Date().addingTimeInterval(t.expires_in - 60)
        if let r = t.refresh_token { Keychain.set(r, for: "refreshToken") } // Spotify may hand out a new one
    }

    // MARK: Helpers

    nonisolated func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first { $0.isKeyWindow } ?? ASPresentationAnchor()
        }
    }

    private static func randomString(_ n: Int) -> String {
        let chars = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
        return String((0..<n).map { _ in chars.randomElement()! }) // system RNG is cryptographically secure
    }

    private static func challenge(for verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func formEncode(_ params: [String: String]) -> String {
        let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        func enc(_ s: String) -> String { s.addingPercentEncoding(withAllowedCharacters: allowed) ?? s }
        return params.map { "\(enc($0.key))=\(enc($0.value))" }.joined(separator: "&")
    }
}

/// Tiny Keychain wrapper. Readable after the first unlock so the app can
/// refresh its login while the phone is locked in the car.
enum Keychain {
    private static func base(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "LyricLine",
         kSecAttrAccount as String: key]
    }

    static func set(_ value: String, for key: String) {
        SecItemDelete(base(key) as CFDictionary)
        var add = base(key)
        add[kSecValueData as String] = Data(value.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        var q = base(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(_ key: String) {
        SecItemDelete(base(key) as CFDictionary)
    }
}
