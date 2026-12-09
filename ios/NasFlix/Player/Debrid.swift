import Foundation

/**
 * Torrents through Real-Debrid: an iPhone can't download a torrent itself (and there's no streaming
 * server to ask), so a stream that is only a release's hash goes to Real-Debrid, which keeps its own
 * copy of popular releases and gives back an ordinary link that plays here.
 *
 * The key stays on this phone (Settings → Playback → Real-Debrid) and is sent to Real-Debrid only.
 */
@MainActor
enum Debrid {

    enum Problem: LocalizedError {
        case message(String)
        var errorDescription: String? {
            if case .message(let text) = self { return text }
            return nil
        }
    }

    private static let api = "https://api.real-debrid.com/rest/1.0"
    private static let defaults = UserDefaults.standard
    private static let video: Set<String> = ["mkv", "mp4", "m4v", "mov", "avi", "ts", "webm", "mpg", "mpeg"]

    /** Real-Debrid's API key, as the user pasted it */
    static var key: String {
        get { (defaults.string(forKey: "debrid.key") ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "debrid.key") }
    }

    /** Whether torrent streams go through Real-Debrid (on, with a key) */
    static var on: Bool {
        get { defaults.object(forKey: "debrid.on") == nil ? true : defaults.bool(forKey: "debrid.on") }
        set { defaults.set(newValue, forKey: "debrid.on") }
    }

    static var ready: Bool { on && !key.isEmpty }

    /**
     * A link for [option] that plays here: the release is handed to Real-Debrid, its file is picked,
     * and Real-Debrid's unrestricted link for it comes back
     */
    static func link(for option: StreamOption) async throws -> (url: String, headers: [String: String]) {
        let token = key
        guard !token.isEmpty else { throw Problem.message("Put your Real-Debrid key in Settings → Playback → Real-Debrid first.") }
        guard option.ih.count == 40 else { throw Problem.message("That stream has no release hash for Real-Debrid.") }

        let added = try await call("POST", "torrents/addMagnet", ["magnet": "magnet:?xt=urn:btih:\(option.ih)"], token)
        guard let id = added["id"] as? String, !id.isEmpty else {
            throw Problem.message("Real-Debrid didn't accept that release.")
        }

        // the release's files: this stream's, else its biggest video
        var files = objects(added["files"])
        for _ in 0..<15 where files.isEmpty {
            try await Task.sleep(for: .seconds(1))
            files = objects((try await call("GET", "torrents/info/\(id)", [:], token))["files"])
        }
        let chosen = pick(files, option)
        _ = try? await call("POST", "torrents/selectFiles/\(id)", ["files": chosen.id.map(String.init) ?? "all"], token)

        // Real-Debrid fetching it: a release it already has is ready at once, others take a while
        var links: [String] = []
        for _ in 0..<40 {
            let info = try await call("GET", "torrents/info/\(id)", [:], token)
            let status = (info["status"] as? String) ?? ""
            links = (info["links"] as? [Any])?.compactMap { $0 as? String } ?? []
            if status == "downloaded", !links.isEmpty { break }
            if ["magnet_error", "error", "virus", "dead"].contains(status) {
                throw Problem.message("Real-Debrid couldn't get that release (\(status)).")
            }
            try await Task.sleep(for: .seconds(2))
        }
        let pick = links.indices.contains(chosen.index) ? links[chosen.index] : links.first
        guard let pick else {
            throw Problem.message("Real-Debrid is still getting this release ready. Try it again in a minute.")
        }

        let stream = try await call("POST", "unrestrict/link", ["link": pick], token)
        guard let url = stream["download"] as? String, URL(string: url) != nil else {
            throw Problem.message("Real-Debrid couldn't give a link for this release.")
        }
        return (url, [:])
    }

    /**
     * The file to play out of the release: the one the addon named ([option.fi], Real-Debrid numbers
     * files from 1, so the stream's index is one less), else the biggest video, else the biggest file
     */
    private static func pick(_ files: [[String: Any]], _ option: StreamOption) -> (id: Int?, index: Int) {
        let selected = files.filter { (($0["selected"] as? NSNumber)?.intValue ?? 1) != 0 }
        if option.fi >= 0, selected.contains(where: { (($0["id"] as? NSNumber)?.intValue ?? 0) == option.fi + 1 }) {
            // (only that one is selected, so its link is the first)
            return (option.fi + 1, 0)
        }
        var playable: (size: Double, index: Int)?
        var any: (size: Double, index: Int)?
        for (i, file) in selected.enumerated() {
            let size = (file["bytes"] as? NSNumber)?.doubleValue ?? 0
            let path = ((file["path"] as? String) ?? "").lowercased()
            if any == nil || size > any!.size { any = (size, i) }
            if path.split(separator: ".").last.map({ video.contains(String($0)) }) ?? false, playable == nil || size > playable!.size {
                playable = (size, i)
            }
        }
        return (nil, (playable ?? any)?.index ?? 0)
    }

    // MARK: - Talking to Real-Debrid

    private static func call(_ method: String, _ path: String, _ form: [String: String], _ token: String) async throws -> [String: Any] {
        guard let url = URL(string: "\(api)/\(path)") else { throw Problem.message("Real-Debrid couldn't be reached.") }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = method
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if method == "POST" {
            var components = URLComponents()
            components.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = (components.percentEncodedQuery ?? "").data(using: .utf8)
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw Problem.message("Real-Debrid couldn't be reached. Check your connection and try again.")
        }
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard code < 400 else {
            throw Problem.message(code == 401 || code == 403 ? "Real-Debrid didn't accept that key." : "Real-Debrid answered \(code). Try again.")
        }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private static func objects(_ value: Any?) -> [[String: Any]] {
        (value as? [Any])?.compactMap { $0 as? [String: Any] } ?? []
    }
}
