import AppKit

// The Like button next to repeat: a heart for Spotify's Liked Songs, a star for Apple Music favourites.
// Apple Music is told through AppleScript. Spotify has no such command, so MyNotch asks Spotify's web API
// (the same sign-in as "Up next", with one extra permission: saving songs).
extension Model {
    var canLike: Bool { return !np.title.isEmpty && (np.app == "Music" || np.app == "Spotify") }

    var likeIcon: String {
        if np.app == "Music" { return liked ? "star.fill" : "star" }
        return liked ? "heart.fill" : "heart"
    }

    var likeHelp: String {
        if np.app == "Music" { return liked ? "Remove from Favourites" : "Add to Favourites" }
        return liked ? "Remove from Liked Songs" : "Add to Liked Songs"
    }

    // A new song started: ask which way the heart or star should show
    func refreshLike() {
        let n = np
        let key = n.title + "|" + n.artist
        likeKey = key
        liked = false
        if n.app == "Music" {
            DispatchQueue.global().async {
                let fav = Music.musicFavourited()
                DispatchQueue.main.async { if self.likeKey == key { self.liked = fav } }
            }
        } else if n.app == "Spotify" && Spotify.connected && Spotify.canLike {
            DispatchQueue.global().async {
                let uri = Music.spotifyURI()
                if !uri.hasPrefix("spotify:track:") { return }
                Spotify.isLiked(uri) { answer in
                    if self.likeKey == key, let yes = answer { self.liked = yes }
                }
            }
        }
    }

    func toggleLike() {
        let n = np
        if !canLike { return }
        let want = !liked
        if n.app == "Music" {
            liked = want
            DispatchQueue.global().async { Music.setMusicFavourite(want) }
            return
        }
        // Spotify
        if !Spotify.connected || !Spotify.canLike {
            toast("heart.slash", "Reconnect Spotify to like songs", "Settings > Music, then press Connect", sound: "none", seconds: 4)
            return
        }
        let key = likeKey
        liked = want
        DispatchQueue.global().async {
            let uri = Music.spotifyURI()
            if !uri.hasPrefix("spotify:track:") {
                DispatchQueue.main.async { if self.likeKey == key { self.liked = !want } }
                return
            }
            Spotify.setLiked(uri, want) { ok in
                if !ok && self.likeKey == key {
                    self.liked = !want
                    self.toast("exclamationmark.triangle.fill", "Couldn't update Liked Songs", "Press Connect again in Settings > Music", sound: "none", seconds: 4)
                }
            }
        }
    }
}
