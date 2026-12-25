import Foundation

struct LyricsResult: Sendable {
    var lines: [LyricLine]
    var message: String?
}

actor LyricsService {
    static let shared = LyricsService()
    private var cache: [String: (Date, LyricsResult)] = [:]

    private struct Record: Decodable {
        var trackName: String?
        var artistName: String?
        var duration: Double?
        var instrumental: Bool?
        var syncedLyrics: String?
        var plainLyrics: String?
    }

    func lyrics(for track: Playback) async throws -> LyricsResult {
        if let lines = SharedStore.lyricsCache.lyrics(for: track, at: Date()) {
            return .init(lines: lines, message: nil)
        }
        if let (expires, result) = cache[track.id], expires > Date() { return result }
        let credits = track.creditedArtists ?? [track.artist]
        var artistNames = LyricsArtistMatching.searchNames(track.artist)
        for credit in credits.dropFirst() {
            if let name = LyricsArtistMatching.searchNames(credit).first, !artistNames.contains(name) {
                artistNames.append(name)
            }
            if artistNames.count >= 4 { break }
        }
        let parameters = ["track_name": track.title, "artist_name": track.artist,
                          "album_name": track.album, "duration": String(Int(track.duration.rounded()))]
        var record: Record?
        var failure: Error?
        do { record = try await request("get", parameters: parameters, as: Record.self) }
        catch LookupError.notFound { }
        catch { failure = error }

        if record?.syncedLyrics == nil, record?.instrumental != true {
            // Title-only discovery also covers artist spellings with no shared search terms.
            let queries = artistNames.map { ["track_name": track.title, "artist_name": $0] }
                + [["track_name": track.title]]
            for query in queries {
                do {
                    let candidates = try await request("search", parameters: query, as: [Record].self)
                    if let match = candidates.first(where: {
                        matches($0.trackName, $0.artistName, $0.duration, track) && $0.syncedLyrics != nil
                    }) {
                        record = match
                        break
                    }
                } catch { failure = error }
            }
        }
        var lines = LRCParser.parse(record?.syncedLyrics ?? "")
        if !hasLyrics(lines) { lines = [] }
        if lines.isEmpty, record?.instrumental != true, isChineseCatalogCandidate(track, artistNames: artistNames) {
            for artist in artistNames where lines.isEmpty {
                do { lines = try await kugou(track, artist: artist) }
                catch LookupError.notFound { }
                catch { failure = error }
            }
            for artist in artistNames where lines.isEmpty {
                do { lines = try await liriqo(track, artist: artist) }
                catch LookupError.notFound { }
                catch { failure = error }
            }
        }
        try Task.checkCancellation()
        if lines.isEmpty, record?.instrumental != true, let failure { throw failure }
        let result = LyricsResult(lines: lines, message: record?.instrumental == true ? "Instrumental ♪"
            : lines.isEmpty ? "No synced lyrics" : nil)
        if cache.count > 50 { cache.removeAll() }
        cache[track.id] = (Date().addingTimeInterval(lines.isEmpty ? 600 : 3600), result)
        // Cache success only: an outage or missing lyrics must not poison later lookups.
        if !lines.isEmpty { try? SharedStore.rememberLyrics(lines, for: track) }
        return result
    }

    private func normalize(_ string: String) -> String {
        LyricsArtistMatching.normalize(string)
    }

    private func matches(_ title: String?, _ artist: String?, _ duration: Double?, _ track: Playback) -> Bool {
        LyricsArtistMatching.matchesRecording(title: title, artist: artist, duration: duration, track: track)
    }

    private func hasLyrics(_ lines: [LyricLine]) -> Bool { lines.contains { !$0.text.isEmpty } }

    private func isChineseCatalogCandidate(_ track: Playback, artistNames: [String]) -> Bool {
        let metadata = track.title + track.artist + track.album
        return LyricsArtistMatching.containsHan(metadata)
            || artistNames.contains(where: LyricsArtistMatching.containsHan)
            || ["cdc", "masiwei", "ddg", "knowknow"].contains(normalize(track.artist))
    }

    private struct KugouSearch: Decodable {
        struct Candidate: Decodable {
            let id: String?
            let accesskey: String?
            let song: String?
            let singer: String?
            let duration: Double?
        }
        let candidates: [Candidate]?
    }

    private func kugou(_ track: Playback, artist: String) async throws -> [LyricLine] {
        let search: KugouSearch = try await requestURL("https://lyrics.kugou.com/search",
            parameters: ["keyword": "\(artist) - \(normalize(track.title))",
                         "ver": "1", "man": "yes", "client": "pc"])
        guard let match = search.candidates?.first(where: {
            $0.id != nil && $0.accesskey != nil && matches($0.song, $0.singer, $0.duration.map { $0 / 1000 }, track)
        }), let id = match.id, let key = match.accesskey else { return [] }
        struct Reply: Decodable { let content: String? }
        let reply: Reply = try await requestURL("https://lyrics.kugou.com/download",
            parameters: ["ver": "1", "client": "pc", "id": id, "accesskey": key, "fmt": "lrc", "charset": "utf8"])
        guard let content = reply.content, let data = Data(base64Encoded: content, options: .ignoreUnknownCharacters),
              let lyrics = String(data: data, encoding: .utf8) else { return [] }
        let lines = LRCParser.parse(lyrics).filter { $0.time <= track.duration }
        return hasLyrics(lines) ? lines : []
    }

    private func liriqo(_ track: Playback, artist: String) async throws -> [LyricLine] {
        struct Reply: Decodable {
            struct Candidate: Decodable {
                struct Line: Decodable { let start: Double; let text: String }
                let title: String?
                let artist: String?
                let duration: Double?
                let timed: [Line]?
            }
            let primary: Candidate?
            let tracks: [Candidate]?
        }
        let identity = [URLQueryItem(name: "title", value: normalize(track.title)),
                        URLQueryItem(name: "artist", value: artist)]
        let fast = URLQueryItem(name: "fast", value: "1")
        let duration = URLQueryItem(name: "duration", value: String(Int(track.duration.rounded())))
        // This provider can return different candidates based on parameter order and duration.
        for query in [identity + [fast], identity + [duration, fast]] {
            let reply: Reply
            do {
                reply = try await requestURL("https://api.liriqo-alfarrizi.my.id/v1/lyrics", queryItems: query)
            } catch LookupError.notFound { continue }
            let candidates = [reply.primary].compactMap { $0 } + (reply.tracks ?? [])
            for candidate in candidates where matches(candidate.title, candidate.artist, candidate.duration, track) {
                let lines = (candidate.timed ?? []).filter { $0.start >= 0 && $0.start <= track.duration * 1000 }
                    .map { LyricLine(time: $0.start / 1000, text: $0.text.trimmingCharacters(in: .whitespacesAndNewlines)) }
                    .sorted { $0.time < $1.time }
                if hasLyrics(lines) { return lines }
            }
        }
        return []
    }

    private enum LookupError: Error { case notFound }

    private func request<T: Decodable>(_ path: String, parameters: [String: String], as type: T.Type) async throws -> T {
        try await requestURL("https://lrclib.net/api/\(path)", parameters: parameters)
    }

    private func requestURL<T: Decodable>(_ url: String, parameters: [String: String]) async throws -> T {
        let query = parameters.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return try await requestURL(url, queryItems: query)
    }

    private func requestURL<T: Decodable>(_ url: String, queryItems: [URLQueryItem]) async throws -> T {
        try Task.checkCancellation()
        var components = URLComponents(string: url)!
        components.queryItems = queryItems
        var request = URLRequest(url: components.url!)
        request.timeoutInterval = 8
        request.setValue("LyricsDrive/1.3.5 (personal CarPlay lyrics companion)", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw ServiceError.message("Invalid lyrics service response") }
        if http.statusCode == 404 { throw LookupError.notFound }
        guard http.statusCode == 200 else { throw ServiceError.message("The free lyrics service is unavailable right now (\(http.statusCode))") }
        return try JSONDecoder().decode(T.self, from: data)
    }
}
