import AppKit
import CryptoKit
import Network

// Spotify "Up next". Uses Spotify's PKCE sign-in, so there is no secret key anywhere.
// The sign-in is saved on your Mac only, in ~/Library/Application Support/MyNotch.
enum Spotify {
    static let dir = NSHomeDirectory() + "/Library/Application Support/MyNotch"
    static var file: String { return dir + "/spotify.json" }
    static let redirect = "http://127.0.0.1:8765/callback"
    // What MyNotch asks Spotify for: what's playing, the queue, and your Liked Songs (for the heart button)
    static let scopes = "user-read-currently-playing user-read-playback-state user-library-read user-library-modify playlist-read-private playlist-read-collaborative playlist-modify-private playlist-modify-public"
    static var connected: Bool { return FileManager.default.fileExists(atPath: file) }
    static var listener: NWListener?

    static func load() -> [String: Any]? {
        guard let d = FileManager.default.contents(atPath: file) else { return nil }
        return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
    }

    static func save(_ d: [String: Any]) {
        try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        guard let data = try? JSONSerialization.data(withJSONObject: d) else { return }
        FileManager.default.createFile(atPath: file, contents: data, attributes: [.posixPermissions: 0o600])
    }

    static func base64url(_ d: Data) -> String {
        return d.base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    static func randomString() -> String {
        return base64url(Data((0..<48).map { _ in UInt8.random(in: 0...255) }))
    }

    static func token(_ fields: [String: String], _ done: @escaping ([String: Any]?) -> Void) {
        var c = URLComponents()
        c.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        var r = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        r.httpBody = c.percentEncodedQuery?.data(using: .utf8)
        URLSession.shared.dataTask(with: r) { data, _, _ in
            let j = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            done(j?["access_token"] == nil ? nil : j)
        }.resume()
    }

    // Opens the browser, then waits for Spotify to send you back to this Mac.
    static func signIn(clientID: String, _ done: @escaping (Bool) -> Void) {
        let verifier = randomString()
        let state = randomString()
        let challenge = base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        listener?.cancel()
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: "127.0.0.1", port: 8765)   // this Mac only
        guard let l = try? NWListener(using: params) else { done(false); return }
        listener = l
        var finished = false
        let finish: (Bool) -> Void = { ok in
            DispatchQueue.main.async {
                if finished { return }
                finished = true
                l.cancel()
                done(ok)
            }
        }
        l.newConnectionHandler = { conn in
            conn.start(queue: .main)
            conn.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                let first = String(data: data ?? Data(), encoding: .utf8)?.components(separatedBy: " ") ?? []
                let q = first.count > 1 ? URLComponents(string: "http://127.0.0.1" + first[1])?.queryItems ?? [] : []
                let code = q.first { $0.name == "code" }?.value
                let good = code != nil && q.first { $0.name == "state" }?.value == state
                let msg = good ? "MyNotch is connected to Spotify. You can close this tab." : "Spotify sign-in didn't work. Try again from MyNotch."
                let body = "<body style='font-family:-apple-system;background:#111;color:#eee;padding:40px'><h2>\(msg)</h2></body>"
                let reply = "HTTP/1.1 200 OK\r\nContent-Type: text/html; charset=utf-8\r\nConnection: close\r\n\r\n" + body
                conn.send(content: reply.data(using: .utf8), completion: .contentProcessed { _ in conn.cancel() })
                guard good, let c = code else { return }
                token(["grant_type": "authorization_code", "code": c, "redirect_uri": redirect,
                       "client_id": clientID, "code_verifier": verifier]) { t in
                    guard let t = t, let refresh = t["refresh_token"] as? String else { finish(false); return }
                    save(["client_id": clientID, "access_token": t["access_token"] as? String ?? "",
                          "refresh_token": refresh, "scope": scopes,
                          "expires_at": Date().timeIntervalSince1970 + (t["expires_in"] as? Double ?? 3600)])
                    finish(true)
                }
            }
        }
        l.start(queue: .main)
        var c = URLComponents(string: "https://accounts.spotify.com/authorize")!
        c.queryItems = [("client_id", clientID), ("response_type", "code"), ("redirect_uri", redirect),
                        ("scope", scopes),
                        ("code_challenge_method", "S256"), ("code_challenge", challenge), ("state", state)]
            .map { URLQueryItem(name: $0.0, value: $0.1) }
        NSWorkspace.shared.open(c.url!)
        DispatchQueue.main.asyncAfter(deadline: .now() + 180) { finish(false) }
    }

    static func accessToken(_ done: @escaping (String?) -> Void) {
        guard var d = load() else { done(nil); return }
        if (d["expires_at"] as? Double ?? 0) - 60 > Date().timeIntervalSince1970 {
            done(d["access_token"] as? String); return
        }
        token(["grant_type": "refresh_token", "refresh_token": d["refresh_token"] as? String ?? "",
               "client_id": d["client_id"] as? String ?? ""]) { t in
            guard let t = t else { done(nil); return }
            d["access_token"] = t["access_token"]
            if let r = t["refresh_token"] as? String { d["refresh_token"] = r }
            d["expires_at"] = Date().timeIntervalSince1970 + (t["expires_in"] as? Double ?? 3600)
            save(d)
            done(d["access_token"] as? String)
        }
    }

    // Older sign-ins were made without permission to save songs: they need pressing Connect again for the heart.
    static var canLike: Bool {
        return (load()?["scope"] as? String ?? "").contains("user-library-modify")
    }

    // Same for playlists: older sign-ins need pressing Connect again
    static var canPlaylist: Bool {
        let s = load()?["scope"] as? String ?? ""
        return s.contains("playlist-modify-private") && s.contains("playlist-read-private")
    }

    // Your playlists that a song can be added to (your own, or shared ones): (id, name). Main thread. Up to 50.
    static func myPlaylists(_ done: @escaping ([(String, String)]) -> Void) {
        accessToken { tok in
            func finish(_ l: [(String, String)]) { DispatchQueue.main.async { done(l) } }
            guard let tok = tok else { finish([]); return }
            func get(_ path: String, _ got: @escaping ([String: Any]?) -> Void) {
                guard let url = URL(string: "https://api.spotify.com/v1" + path) else { got(nil); return }
                var r = URLRequest(url: url)
                r.setValue("Bearer " + tok, forHTTPHeaderField: "Authorization")
                r.timeoutInterval = 8
                URLSession.shared.dataTask(with: r) { data, resp, _ in
                    let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                    got(code == 200 ? data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any] : nil)
                }.resume()
            }
            get("/me") { me in
                let myID = me?["id"] as? String ?? ""
                get("/me/playlists?limit=50") { list in
                    let items = list?["items"] as? [[String: Any]] ?? []
                    var out: [(String, String)] = []
                    for p in items {
                        guard let id = p["id"] as? String, let name = p["name"] as? String else { continue }
                        let owner = (p["owner"] as? [String: Any])?["id"] as? String ?? ""
                        let shared = p["collaborative"] as? Bool ?? false
                        if owner == myID || shared { out.append((id, name)) }
                    }
                    finish(out)
                }
            }
        }
    }

    // Put a song at the end of a playlist. Main thread: did Spotify accept it?
    static func addToPlaylist(_ playlist: String, _ uri: String, _ done: @escaping (Bool) -> Void) {
        accessToken { tok in
            guard let tok = tok, let url = URL(string: "https://api.spotify.com/v1/playlists/" + playlist + "/items") else {
                DispatchQueue.main.async { done(false) }
                return
            }
            var r = URLRequest(url: url)
            r.httpMethod = "POST"
            r.setValue("Bearer " + tok, forHTTPHeaderField: "Authorization")
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: ["uris": [uri]])
            r.timeoutInterval = 8
            URLSession.shared.dataTask(with: r) { _, resp, _ in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                DispatchQueue.main.async { done((200...201).contains(code)) }
            }.resume()
        }
    }

    static func removeFromPlaylist(_ playlist: String, _ uri: String, _ done: @escaping (Bool) -> Void) {
        accessToken { tok in
            guard let tok = tok, let url = URL(string: "https://api.spotify.com/v1/playlists/" + playlist + "/items") else {
                DispatchQueue.main.async { done(false) }; return
            }
            var r = URLRequest(url: url)
            r.httpMethod = "DELETE"
            r.setValue("Bearer " + tok, forHTTPHeaderField: "Authorization")
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try? JSONSerialization.data(withJSONObject: ["tracks": [["uri": uri]]])
            r.timeoutInterval = 8
            URLSession.shared.dataTask(with: r) { _, resp, _ in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                DispatchQueue.main.async { done((200...204).contains(code)) }
            }.resume()
        }
    }

    // Playlist ids containing the current track. The callback is delivered on the main thread.
    static func playlistsContaining(_ playlistIDs: [String], uri: String, _ done: @escaping (Set<String>) -> Void) {
        guard !playlistIDs.isEmpty, uri.hasPrefix("spotify:track:") else { done([]); return }
        accessToken { tok in
            guard let tok = tok else { DispatchQueue.main.async { done([]) }; return }
            let group = DispatchGroup()
            let lock = NSLock()
            var containing = Set<String>()
            for id in playlistIDs {
                guard let url = URL(string: "https://api.spotify.com/v1/playlists/\(id)/items?limit=100") else { continue }
                group.enter()
                var request = URLRequest(url: url)
                request.setValue("Bearer " + tok, forHTTPHeaderField: "Authorization")
                request.timeoutInterval = 8
                URLSession.shared.dataTask(with: request) { data, response, _ in
                    defer { group.leave() }
                    guard (response as? HTTPURLResponse)?.statusCode == 200,
                          let object = data.flatMap({ try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any],
                          let items = object["items"] as? [[String: Any]] else { return }
                    let found = items.contains { item in
                        let track = (item["track"] ?? item["episode"]) as? [String: Any]
                        return (track?["uri"] as? String) == uri
                    }
                    if found { lock.lock(); containing.insert(id); lock.unlock() }
                }.resume()
            }
            group.notify(queue: .main) { done(containing) }
        }
    }

    static func encodeURI(_ uri: String) -> String {
        return uri.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? uri
    }

    // Is this song in Liked Songs? Calls back on the main thread with true / false, or nil if it couldn't tell.
    static func isLiked(_ uri: String, _ done: @escaping (Bool?) -> Void) {
        accessToken { tok in
            guard let tok = tok, let url = URL(string: "https://api.spotify.com/v1/me/library/contains?uris=" + encodeURI(uri)) else {
                DispatchQueue.main.async { done(nil) }
                return
            }
            var r = URLRequest(url: url)
            r.setValue("Bearer " + tok, forHTTPHeaderField: "Authorization")
            r.timeoutInterval = 8
            URLSession.shared.dataTask(with: r) { data, resp, _ in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                let list = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [Bool]
                DispatchQueue.main.async { done(code == 200 ? list?.first : nil) }
            }.resume()
        }
    }

    // Save a song to Liked Songs, or take it out. Calls back on the main thread: did Spotify accept it?
    static func setLiked(_ uri: String, _ on: Bool, _ done: @escaping (Bool) -> Void) {
        accessToken { tok in
            guard let tok = tok, let url = URL(string: "https://api.spotify.com/v1/me/library?uris=" + encodeURI(uri)) else {
                DispatchQueue.main.async { done(false) }
                return
            }
            var r = URLRequest(url: url)
            r.httpMethod = on ? "PUT" : "DELETE"
            r.setValue("Bearer " + tok, forHTTPHeaderField: "Authorization")
            r.timeoutInterval = 8
            URLSession.shared.dataTask(with: r) { _, resp, _ in
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                DispatchQueue.main.async { done((200...204).contains(code)) }
            }.resume()
        }
    }

    // The next song in your queue as "Title|Artist" (empty if unknown).
    static func next(_ done: @escaping (String) -> Void) {
        accessToken { tok in
            guard let tok = tok else { return }
            var r = URLRequest(url: URL(string: "https://api.spotify.com/v1/me/player/queue")!)
            r.setValue("Bearer " + tok, forHTTPHeaderField: "Authorization")
            r.timeoutInterval = 8
            URLSession.shared.dataTask(with: r) { data, _, _ in
                let j = data.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
                var out = ""
                if let item = (j?["queue"] as? [[String: Any]])?.first {
                    let name = item["name"] as? String ?? ""
                    let artists = (item["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String }.joined(separator: ", ")
                    let who = artists ?? (item["show"] as? [String: Any])?["name"] as? String ?? ""
                    out = name.replacingOccurrences(of: "|", with: "/") + "|" + who.replacingOccurrences(of: "|", with: "/")
                }
                DispatchQueue.main.async { done(out) }
            }.resume()
        }
    }
}
