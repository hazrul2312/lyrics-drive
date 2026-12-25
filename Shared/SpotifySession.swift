import Foundation

struct SpotifyCredentials: Codable, Sendable {
    var clientID: String
    var accessToken: String
    var refreshToken: String
    var expiry: Date
    var scopes: String? = nil

    var canReadPlaybackState: Bool {
        scopes?.split(separator: " ").contains("user-read-playback-state") == true
    }
}

enum ServiceError: LocalizedError {
    case message(String)
    case rateLimited(TimeInterval)
    var errorDescription: String? {
        switch self {
        case .message(let message): return message
        case .rateLimited: return "Spotify rate limit reached, retrying shortly"
        }
    }
}

actor SpotifySession {
    static let shared = SpotifySession()
    private var refreshTask: Task<String, Error>?
    private var blockedUntil = Date.distantPast

    func store(_ credentials: SpotifyCredentials) throws {
        try SharedStore.save(credentials, key: "spotify")
    }

    func logout() {
        refreshTask?.cancel()
        refreshTask = nil
        SharedStore.remove("spotify")
        SharedStore.remove("snapshot")
    }

    func token(force: Bool = false) async throws -> String {
        guard let credentials = SharedStore.load("spotify", as: SpotifyCredentials.self) else {
            throw ServiceError.message("Connect Spotify first")
        }
        if !force, credentials.expiry > Date().addingTimeInterval(60) { return credentials.accessToken }
        if let refreshTask { return try await refreshTask.value }
        let task = Task<String, Error> {
            let response = try await Self.tokenRequest([
                "client_id": credentials.clientID, "grant_type": "refresh_token",
                "refresh_token": credentials.refreshToken
            ])
            let updated = SpotifyCredentials(clientID: credentials.clientID, accessToken: response.access_token,
                refreshToken: response.refresh_token ?? credentials.refreshToken,
                expiry: Date().addingTimeInterval(response.expires_in),
                scopes: response.scope ?? credentials.scopes)
            // Do not re-create credentials if the person disconnected during the request.
            guard SharedStore.load("spotify", as: SpotifyCredentials.self)?.refreshToken == credentials.refreshToken else {
                throw ServiceError.message("Login status changed, please try again")
            }
            try SharedStore.save(updated, key: "spotify")
            return updated.accessToken
        }
        refreshTask = task
        defer { refreshTask = nil }
        return try await task.value
    }

    struct TokenResponse: Decodable, Sendable {
        var access_token: String
        var refresh_token: String?
        var expires_in: TimeInterval
        var scope: String?
    }

    static func tokenRequest(_ parameters: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 20
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        request.httpBody = parameters.sorted { $0.key < $1.key }.map {
            "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }.joined(separator: "&").data(using: .utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw ServiceError.message("Spotify authorization failed. Check the Client ID and redirect, or reconnect Spotify")
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    func currentlyPlaying() async throws -> Playback? {
        let lookup = try await departurePlayback()
        guard let playback = lookup.playback else {
            // Absence of a cloud session is not confirmation that the phone
            // stopped offline playback. Let callers retain a labelled estimate.
            throw ServiceError.message(lookup.detail)
        }
        return playback
    }

    /// Read-only fallback; never starts music or guesses from listening history.
    func departurePlayback() async throws -> (playback: Playback?, detail: String) {
        let primary = try await readPlayback(path: "currently-playing")
        if let playback = primary.playback { return (playback, primary.summary) }
        guard SharedStore.load("spotify", as: SpotifyCredentials.self)?.canReadPlaybackState == true else {
            return (nil, "Current song: \(primary.summary). Update Spotify read-only access in Settings, then try again.")
        }
        let fallback = try await readPlayback(path: "")
        return (fallback.playback, "Current song: \(primary.summary); full status: \(fallback.summary)")
    }

    private func readPlayback(path: String) async throws -> SpotifyPlaybackResult {
        if Date() < blockedUntil { throw ServiceError.rateLimited(blockedUntil.timeIntervalSinceNow) }
        for attempt in 0...1 {
            let access = try await token(force: attempt == 1)
            var request = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player" + (path.isEmpty ? "" : "/" + path))!)
            request.cachePolicy = .reloadIgnoringLocalCacheData
            request.timeoutInterval = 15
            request.setValue("Bearer \(access)", forHTTPHeaderField: "Authorization")
            let (data, response) = try await URLSession.shared.data(for: request)
            let receivedAt = Date()
            guard let http = response as? HTTPURLResponse else { throw ServiceError.message("Invalid Spotify response") }
            if http.statusCode == 204 { return .unavailable("No playback session on the server (204)") }
            if http.statusCode == 401, attempt == 0 { continue }
            if http.statusCode == 429 {
                let wait = max(5, min(3600, Double(http.value(forHTTPHeaderField: "Retry-After") ?? "30") ?? 30))
                blockedUntil = Date().addingTimeInterval(wait)
                throw ServiceError.rateLimited(wait)
            }
            guard http.statusCode == 200 else {
                throw ServiceError.message(http.statusCode == 403
                    ? "Spotify denied access: check your developer app's Premium status and User Management list"
                    : "Spotify playback is unavailable right now (\(http.statusCode))")
            }
            return try SpotifyPlaybackResult.decode(data, status: http.statusCode, receivedAt: receivedAt)
        }
        throw ServiceError.message("Spotify login expired, please reconnect")
    }
}
