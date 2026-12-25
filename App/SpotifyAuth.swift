import AuthenticationServices
import Combine
import CryptoKit
import Security
import UIKit

@MainActor
final class SpotifyAuth: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = SpotifyAuth()
    static let redirectURI = "lyricscarplay://spotify-callback"
    @Published var isAuthorized = SharedStore.load("spotify", as: SpotifyCredentials.self) != nil
    @Published var errorMessage = ""
    @Published var isConnecting = false
    @Published var clientID = UserDefaults.standard.string(forKey: "spotify.clientID")
        ?? (Bundle.main.object(forInfoDictionaryKey: "SpotifyClientID") as? String ?? "")
    private var session: ASWebAuthenticationSession?
    private var verifier = ""
    private var state = ""

    func login() {
        guard !isConnecting else { return }
        let id = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard id.count == 32, id.allSatisfy(\.isHexDigit) else {
            errorMessage = "Enter the 32-character Client ID from your Spotify Developer app (not the Client Secret)"
            return
        }
        UserDefaults.standard.set(id, forKey: "spotify.clientID")
        verifier = Self.randomToken()
        state = Self.randomToken()
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
        var url = URLComponents(string: "https://accounts.spotify.com/authorize")!
        url.queryItems = ["client_id": id, "response_type": "code", "redirect_uri": Self.redirectURI,
            "scope": "user-read-currently-playing user-read-playback-state", "code_challenge_method": "S256",
            "code_challenge": challenge, "state": state].map { URLQueryItem(name: $0.key, value: $0.value) }
        isConnecting = true
        errorMessage = ""
        session = ASWebAuthenticationSession(url: url.url!, callbackURLScheme: "lyricscarplay") { [weak self] callback, error in
            Task { @MainActor in
                guard let self else { return }
                defer { self.isConnecting = false; self.session = nil; self.verifier = ""; self.state = "" }
                guard error == nil, let callback else {
                    self.errorMessage = "Login not finished, you can connect again"
                    return
                }
                guard callback.scheme == "lyricscarplay", callback.host == "spotify-callback",
                      let parts = URLComponents(url: callback, resolvingAgainstBaseURL: false) else {
                    self.errorMessage = "Authorization redirect does not match"
                    return
                }
                func value(_ key: String) -> String? { parts.queryItems?.first { $0.name == key }?.value }
                guard value("state") == self.state, !self.state.isEmpty else {
                    self.errorMessage = "Authorization check failed, please reconnect"
                    return
                }
                guard let code = value("code"), value("error") == nil else {
                    self.errorMessage = "Permission to read Spotify playback was not granted"
                    return
                }
                do {
                    let token = try await SpotifySession.tokenRequest(["client_id": id, "grant_type": "authorization_code",
                        "code": code, "redirect_uri": Self.redirectURI, "code_verifier": self.verifier])
                    guard let refresh = token.refresh_token else { throw ServiceError.message("Spotify did not provide a refresh token, please reconnect") }
                    try await SpotifySession.shared.store(.init(clientID: id, accessToken: token.access_token,
                        refreshToken: refresh, expiry: Date().addingTimeInterval(token.expires_in),
                        scopes: token.scope ?? "user-read-currently-playing user-read-playback-state"))
                    self.isAuthorized = true
                } catch { self.errorMessage = error.localizedDescription }
            }
        }
        session?.presentationContextProvider = self
        if session?.start() != true { isConnecting = false; errorMessage = "Could not open the Spotify authorization page" }
    }

    func logout() async {
        session?.cancel()
        session = nil
        await LyricsEngine.shared.stop()
        DeparturePreparation.shared.disconnect()
        await SpotifySession.shared.logout()
        isAuthorized = false
        isConnecting = false
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first(where: \.isKeyWindow) ?? ASPresentationAnchor()
    }

    private static func randomToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 48)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else {
            // CryptoKit uses the platform CSPRNG as well.
            return SymmetricKey(size: .bits256).withUnsafeBytes { Data($0).base64URL }
        }
        return Data(bytes).base64URL
    }
}

private extension Data {
    var base64URL: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
