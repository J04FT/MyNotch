import AppKit

// Talks to Spotify and Apple Music with AppleScript. Never opens either app just to look.
enum Music {
    static let ids = ["Spotify": "com.spotify.client", "Music": "com.apple.Music"]

    // After a player says it has stopped (which it also does while quitting), leave it alone for a
    // few seconds: asking a quitting app anything makes macOS open it again.
    static var quietUntil: [String: Date] = [:]
    static let quietLock = NSLock()
    static func hush(_ app: String, for secs: Double = 4) {
        quietLock.lock(); quietUntil[app] = Date().addingTimeInterval(secs); quietLock.unlock()
    }
    static func isRunning(_ app: String) -> Bool {
        guard let id = ids[app] else { return false }
        quietLock.lock(); let quiet = (quietUntil[app] ?? .distantPast) > Date(); quietLock.unlock()
        if quiet { return false }
        return NSRunningApplication.runningApplications(withBundleIdentifier: id).contains { !$0.isTerminated }
    }

    static func script(_ lines: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = lines.flatMap { ["-e", $0] }
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8)?.trimmingCharacters(in: .newlines) ?? ""
    }

    static func nowPlaying() -> NowPlaying {
        var best = NowPlaying()
        for app in ["Spotify", "Music"] where isRunning(app) {
            let extra = app == "Spotify"
                ? " & linefeed & (shuffling as text) & linefeed & (repeating as text) & linefeed & (artwork url of current track)"
                : " & linefeed & (shuffle enabled as text) & linefeed & (song repeat as text)"
            let out = script(["if application \"\(app)\" is running then", "tell application \"\(app)\" to if player state is not stopped then return (player state as text) & linefeed & (name of current track) & linefeed & (artist of current track) & linefeed & (player position as text) & linefeed & (duration of current track as text)" + extra, "end if"])
            let p = out.components(separatedBy: "\n")
            if p.count < 5 { continue }
            var n = NowPlaying()
            n.app = app; n.state = p[0]; n.title = p[1]; n.artist = p[2]
            n.pos = Double(p[3].replacingOccurrences(of: ",", with: ".")) ?? 0
            n.dur = Double(p[4].replacingOccurrences(of: ",", with: ".")) ?? 0
            if p.count > 6 {
                n.shuffle = p[5] == "true"
                let r = p[6].lowercased()
                n.repeatMode = (r == "true" || r == "all") ? "all" : (r == "one" ? "one" : "off")
            }
            if app == "Spotify" {
                n.dur /= 1000                               // Spotify gives milliseconds
                if p.count > 7 { n.art = p[7] }
            }
            if n.state == "playing" { best = n; break }
            if best.app.isEmpty { best = n }
        }
        if best.app == "Music" { best.art = musicArt(best.title + "|" + best.artist) }
        return best
    }

    // ---- Like button ----
    // Apple Music: the song's favourite star (older versions call it "loved"). Only asked when Music is already open.
    static func musicFavourited() -> Bool {
        if !isRunning("Music") { return false }
        let out = script(["tell application \"Music\"", "try", "return (favorited of current track) as text", "on error",
                          "try", "return (loved of current track) as text", "on error", "return \"false\"", "end try", "end try", "end tell"])
        return out == "true"
    }
    static func setMusicFavourite(_ on: Bool) {
        if !isRunning("Music") { return }
        let v = on ? "true" : "false"
        _ = script(["tell application \"Music\"", "try", "set favorited of current track to \(v)", "on error",
                    "try", "set loved of current track to \(v)", "end try", "end try", "end tell"])
    }
    // Apple Music: your own playlists (not Smart ones, which can't be added to), and adding the song playing to one
    static func musicPlaylists() -> [String] {
        if !isRunning("Music") { return [] }
        func ask(_ filter: String) -> [String] {
            let out = script(["tell application \"Music\"", "try", "set ns to name of every user playlist\(filter)", "on error", "set ns to {}", "end try",
                              "set AppleScript's text item delimiters to linefeed", "set t to ns as text", "set AppleScript's text item delimiters to \"\"", "return t", "end tell"])
            return out.components(separatedBy: "\n").filter { !$0.isEmpty }
        }
        let own = ask(" whose smart is false")
        return own.isEmpty ? ask("") : own
    }
    static func addToMusicPlaylist(_ name: String) -> Bool {
        if !isRunning("Music") { return false }
        let safe = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let out = script(["tell application \"Music\"", "try", "duplicate current track to playlist \"\(safe)\"", "return \"ok\"", "on error", "return \"fail\"", "end try", "end tell"])
        return out == "ok"
    }

    static func removeFromMusicPlaylist(_ name: String) -> Bool {
        if !isRunning("Music") { return false }
        let safe = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let out = script(["tell application \"Music\"", "try", "set tid to database ID of current track", "delete (every track of playlist \"\(safe)\" whose database ID is tid)", "return \"ok\"", "on error", "return \"fail\"", "end try", "end tell"])
        return out == "ok"
    }

    static func playlistsContainingCurrentTrack(_ names: [String]) -> Set<String> {
        guard !names.isEmpty else { return [] }
        let result = script([
            "tell application \"Music\"",
            "set tid to database ID of current track",
            "set hits to {}",
            "repeat with p in (every user playlist whose smart is false)",
            "try",
            "if (exists (some track of p whose database ID is tid)) then set end of hits to (name of p)",
            "end try",
            "end repeat",
            "set AppleScript's text item delimiters to linefeed",
            "return hits as text",
            "end tell"
        ])
        return Set(result.split(separator: "\n").map(String.init)).intersection(names)
    }
    // Spotify: the song's address (spotify:track:...), which the web API needs for Liked Songs
    static func spotifyURI() -> String {
        if !isRunning("Spotify") { return "" }
        return script(["tell application \"Spotify\"", "try", "return spotify url of current track", "on error", "return \"\"", "end try", "end tell"])
    }

    // Music hands over the picture itself, so save it once per song.
    static var artKey = ""
    static func musicArt(_ key: String) -> String {
        let dir = NSHomeDirectory() + "/Library/Caches/MyNotch"
        let file = dir + "/music-art.img"
        if key != artKey {
            artKey = key
            try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(atPath: file)
            _ = script(["if application \"Music\" is running then", "tell application \"Music\" to set d to raw data of artwork 1 of current track",
                        "set f to open for access (POSIX file \"\(file)\") with write permission",
                        "set eof f to 0", "write d to f", "close access f", "end if"])
        }
        return FileManager.default.fileExists(atPath: file) ? "file:" + file : ""
    }

    // Send a command to whichever player is in use.
    static func send(_ command: String, to current: String) {
        var app = current
        if app.isEmpty {
            app = ["Spotify", "Music"].first(where: isRunning) ?? ""
        }
        if app.isEmpty {
            let preference = UserDefaults.standard.string(forKey: "music.preferredPlayer") ?? "auto"
            if preference == "Spotify" || preference == "Music" {
                app = preference
            } else {
                let hasSpotify = NSWorkspace.shared.urlForApplication(withBundleIdentifier: ids["Spotify"]!) != nil
                app = hasSpotify ? "Spotify" : "Music"
            }
        }
        DispatchQueue.global().async {
            if app == "Music" && command == "play" {
                // Music's bare `play` command is a no-op when no current track
                // is selected. Start Recently Played, with a library fallback.
                _ = script([
                    "tell application \"Music\"",
                    "if exists playlist \"Recently Played\" then",
                    "set recentPlaylist to playlist \"Recently Played\"",
                    "if (count of tracks of recentPlaylist) > 0 then",
                    "play track 1 of recentPlaylist",
                    "else if (count of tracks of library playlist 1) > 0 then",
                    "play track 1 of library playlist 1",
                    "end if",
                    "else if (count of tracks of library playlist 1) > 0 then",
                    "play track 1 of library playlist 1",
                    "end if",
                    "end tell"
                ])
            } else {
                _ = script(["tell application \"\(app)\" to \(command)"])
            }
        }
    }
}
