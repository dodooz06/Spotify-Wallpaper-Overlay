import Foundation

/// One time-synced line of lyrics.
struct LyricLine: Equatable {
    /// When the line starts, in seconds from the beginning of the track.
    let start: Double
    /// Empty for an instrumental gap.
    let text: String
}

struct Lyrics: Equatable {
    enum Source: String { case spotify, lrclib }

    let trackID: String
    let lines: [LyricLine]
    let source: Source

    /// The line being sung at `position` seconds, or nil before the first line.
    func lineIndex(at position: Double) -> Int? {
        // Lines are sorted; a binary search keeps the 20 Hz tick cheap.
        var low = 0, high = lines.count - 1, found: Int?
        while low <= high {
            let mid = (low + high) / 2
            if lines[mid].start <= position {
                found = mid
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return found
    }
}

/// Fetches time-synced lyrics for the playing track.
///
/// 1. Spotify's own lyrics (the same data its karaoke view uses) via the internal,
///    UNOFFICIAL `color-lyrics` endpoint. It needs the logged-in web token, so it only
///    works after connecting Spotify, and it can break whenever Spotify changes it.
/// 2. LRCLIB (lrclib.net), a free, open database of synced lyrics, as the fallback.
///
/// Only line-synced lyrics are returned: unsynced text cannot follow the song.
final class LyricsClient {
    typealias TokenProvider = (@escaping (String?) -> Void) -> Void

    private let session: URLSession
    private let token: TokenProvider
    /// Only hits are cached, so a network hiccup doesn't hide a song's lyrics for good.
    private var cache: [String: Lyrics] = [:]
    private var cacheOrder: [String] = []
    private let cacheLimit = 40

    private let browserUserAgent = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) " +
        "AppleWebKit/537.36 (KHTML, like Gecko) Chrome/125.0.0.0 Safari/537.36"
    /// LRCLIB asks clients to identify themselves.
    private let lrclibUserAgent =
        "SpotifyWallpaper (https://github.com/finchett/Spotify-Wallpaper-Overlay)"

    init(token: @escaping TokenProvider) {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 10
        session = URLSession(configuration: config)
        self.token = token
    }

    /// Calls back on the main queue with the lyrics, or nil if none are synced.
    func fetch(for track: NowPlaying, completion: @escaping (Lyrics?) -> Void) {
        if let cached = cache[track.id] {
            completion(cached)
            return
        }
        let finish: (Lyrics?) -> Void = { [weak self] lyrics in
            DispatchQueue.main.async {
                if let lyrics { self?.store(lyrics, for: track.id) }
                completion(lyrics)
            }
        }
        fetchFromSpotify(track) { [weak self] lyrics in
            guard let self else { return }
            if let lyrics {
                finish(lyrics)
            } else {
                self.fetchFromLRCLIB(track, completion: finish)
            }
        }
    }

    private func store(_ lyrics: Lyrics, for trackID: String) {
        if cache.updateValue(lyrics, forKey: trackID) == nil {
            cacheOrder.append(trackID)
        }
        while cacheOrder.count > cacheLimit {
            cache.removeValue(forKey: cacheOrder.removeFirst())
        }
    }

    // MARK: - Spotify

    private func fetchFromSpotify(_ track: NowPlaying, completion: @escaping (Lyrics?) -> Void) {
        // Local files ("spotify:local:…") have no Spotify lyrics.
        guard track.id.hasPrefix("spotify:track:"),
              Credentials.hasStoredCookie() else {
            completion(nil)
            return
        }
        let base62 = String(track.id.dropFirst("spotify:track:".count))
        token { [weak self] token in
            guard let self, let token,
                  var comps = URLComponents(string:
                    "https://spclient.wg.spotify.com/color-lyrics/v2/track/\(base62)")
            else { completion(nil); return }
            comps.queryItems = [
                URLQueryItem(name: "format", value: "json"),
                URLQueryItem(name: "vocalRemoval", value: "false"),
                URLQueryItem(name: "market", value: "from_token"),
            ]
            guard let url = comps.url else { completion(nil); return }
            var request = URLRequest(url: url)
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            request.setValue("WebPlayer", forHTTPHeaderField: "app-platform")
            request.setValue("application/json", forHTTPHeaderField: "Accept")
            request.setValue(self.browserUserAgent, forHTTPHeaderField: "User-Agent")
            request.setValue("https://open.spotify.com/", forHTTPHeaderField: "Referer")
            request.setValue("https://open.spotify.com", forHTTPHeaderField: "Origin")

            self.session.dataTask(with: request) { data, response, _ in
                let status = (response as? HTTPURLResponse)?.statusCode ?? -1
                guard status == 200, let data,
                      let lyrics = Self.parseSpotify(data, trackID: track.id) else {
                    lyricsLog("spotify lyrics unavailable (HTTP \(status)) for \(track.title)")
                    completion(nil)
                    return
                }
                lyricsLog("spotify lyrics: \(lyrics.lines.count) lines for \(track.title)")
                completion(lyrics)
            }.resume()
        }
    }

    static func parseSpotify(_ data: Data, trackID: String) -> Lyrics? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let body = json["lyrics"] as? [String: Any],
              (body["syncType"] as? String) == "LINE_SYNCED",
              let rawLines = body["lines"] as? [[String: Any]] else { return nil }
        let lines: [LyricLine] = rawLines.compactMap { raw in
            // startTimeMs arrives as a string; accept a number too.
            let ms = (raw["startTimeMs"] as? String).flatMap(Double.init) ??
                (raw["startTimeMs"] as? NSNumber)?.doubleValue
            guard let ms else { return nil }
            let words = (raw["words"] as? String) ?? ""
            return LyricLine(start: ms / 1000, text: Self.clean(words))
        }
        return makeLyrics(lines, trackID: trackID, source: .spotify)
    }

    // MARK: - LRCLIB

    private func fetchFromLRCLIB(_ track: NowPlaying, completion: @escaping (Lyrics?) -> Void) {
        guard !track.title.isEmpty, !track.artist.isEmpty else {
            completion(nil)
            return
        }
        var comps = URLComponents(string: "https://lrclib.net/api/get")!
        var items = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist),
            URLQueryItem(name: "album_name", value: track.album),
        ]
        if track.durationMs > 0 {
            items.append(URLQueryItem(
                name: "duration",
                value: String(Int((Double(track.durationMs) / 1000).rounded()))))
        }
        comps.queryItems = items
        requestLRCLIB(comps.url) { [weak self] json in
            guard let self else { return }
            if let object = json as? [String: Any],
               let lyrics = self.lyrics(fromLRCLIB: object, trackID: track.id) {
                lyricsLog("lrclib lyrics: \(lyrics.lines.count) lines for \(track.title)")
                completion(lyrics)
                return
            }
            self.searchLRCLIB(track, completion: completion)
        }
    }

    /// The exact lookup misses when album names or durations differ slightly, so search
    /// by title and artist and take the closest synced match.
    private func searchLRCLIB(_ track: NowPlaying, completion: @escaping (Lyrics?) -> Void) {
        var comps = URLComponents(string: "https://lrclib.net/api/search")!
        comps.queryItems = [
            URLQueryItem(name: "track_name", value: track.title),
            URLQueryItem(name: "artist_name", value: track.artist),
        ]
        requestLRCLIB(comps.url) { [weak self] json in
            guard let self, let results = json as? [[String: Any]] else {
                completion(nil)
                return
            }
            let target = Double(track.durationMs) / 1000
            let synced = results.filter {
                !(($0["syncedLyrics"] as? String) ?? "").isEmpty
            }
            let best = synced.min { a, b in
                let da = abs(((a["duration"] as? NSNumber)?.doubleValue ?? 0) - target)
                let db = abs(((b["duration"] as? NSNumber)?.doubleValue ?? 0) - target)
                return da < db
            }
            // A wildly different length is almost certainly another recording.
            if let best,
               target <= 0 || abs(((best["duration"] as? NSNumber)?.doubleValue ?? target) - target) < 8,
               let lyrics = self.lyrics(fromLRCLIB: best, trackID: track.id) {
                lyricsLog("lrclib search lyrics: \(lyrics.lines.count) lines for \(track.title)")
                completion(lyrics)
            } else {
                lyricsLog("no synced lyrics for \(track.title)")
                completion(nil)
            }
        }
    }

    private func requestLRCLIB(_ url: URL?, completion: @escaping (Any?) -> Void) {
        guard let url else { completion(nil); return }
        var request = URLRequest(url: url)
        request.setValue(lrclibUserAgent, forHTTPHeaderField: "User-Agent")
        session.dataTask(with: request) { data, response, _ in
            let status = (response as? HTTPURLResponse)?.statusCode ?? -1
            guard status == 200, let data else { completion(nil); return }
            completion(try? JSONSerialization.jsonObject(with: data))
        }.resume()
    }

    private func lyrics(fromLRCLIB object: [String: Any], trackID: String) -> Lyrics? {
        if (object["instrumental"] as? Bool) == true { return nil }
        guard let synced = object["syncedLyrics"] as? String, !synced.isEmpty else {
            return nil
        }
        return Self.makeLyrics(Self.parseLRC(synced), trackID: trackID, source: .lrclib)
    }

    /// Parses LRC text: `[mm:ss.xx] words`, possibly with several stamps on one line.
    static func parseLRC(_ text: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        for rawLine in text.components(separatedBy: .newlines) {
            var rest = Substring(rawLine)
            var stamps: [Double] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<close]
                if let seconds = parseStamp(tag) { stamps.append(seconds) }
                rest = rest[rest.index(after: close)...]
            }
            let words = clean(String(rest))
            lines += stamps.map { LyricLine(start: $0, text: words) }
        }
        return lines
    }

    private static func parseStamp(_ tag: Substring) -> Double? {
        let parts = tag.split(separator: ":")
        guard parts.count == 2,
              let minutes = Double(parts[0]),
              let seconds = Double(parts[1]) else { return nil }
        return minutes * 60 + seconds
    }

    private static func clean(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Spotify marks instrumental breaks with a music note.
        return trimmed == "♪" ? "" : trimmed
    }

    /// Sorts, merges back-to-back instrumental gaps, and rejects lyrics with no words.
    private static func makeLyrics(
        _ raw: [LyricLine],
        trackID: String,
        source: Lyrics.Source
    ) -> Lyrics? {
        var lines: [LyricLine] = []
        for line in raw.sorted(by: { $0.start < $1.start }) {
            if line.text.isEmpty, lines.last?.text.isEmpty == true { continue }
            lines.append(line)
        }
        while lines.last?.text.isEmpty == true { lines.removeLast() }
        guard lines.contains(where: { !$0.text.isEmpty }) else { return nil }
        return Lyrics(trackID: trackID, lines: lines, source: source)
    }
}

func lyricsLog(_ message: String) {
    FileHandle.standardError.write(Data("[lyrics] \(message)\n".utf8))
}
