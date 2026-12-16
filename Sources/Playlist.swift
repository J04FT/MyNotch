import SwiftUI
import AppKit

// "Add to playlist": a button beside the heart opens a short list of your playlists under the music controls.
// Click one and the song playing goes on the end of it.
// Apple Music is told through AppleScript. Spotify goes through its web API (same sign-in as the heart).
struct PlaylistItem: Identifiable {
    let id: String       // Spotify's playlist id, or the playlist's name in Apple Music
    let name: String
    var containsSong: Bool = false
}

func playlistPanelHeight(_ m: Model) -> CGFloat {
    if m.playlists.isEmpty { return 44 }
    return CGFloat(min(m.playlists.count, 5)) * 28 + 12
}

struct PlaylistPanel: View {
    @ObservedObject var m: Model
    var body: some View {
        Group {
            if m.playlists.isEmpty {
                Text(m.playlistNote)
                    .font(mono(11, .semibold)).foregroundColor(dim)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 2) {
                        ForEach(m.playlists) { p in
                            Button(action: { m.togglePlaylistMembership(p) }) {
                                HStack(spacing: 8) {
                                    Image(systemName: "music.note.list").font(.system(size: 10, weight: .bold)).foregroundColor(m.tint)
                                    Text(p.name).font(mono(11, .semibold)).foregroundColor(.white).lineLimit(1)
                                    Spacer(minLength: 0)
                                    if p.containsSong {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 11, weight: .bold))
                                            .foregroundColor(m.tint)
                                    }
                                }
                                .padding(.horizontal, 10)
                                .frame(height: 26)
                                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.white.opacity(0.06)))
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(Press())
                        }
                    }
                    .padding(.horizontal, 18)
                }
            }
        }
        .frame(height: playlistPanelHeight(m) - 6)
        .padding(.top, 6)
    }
}

extension Model {
    var canPlaylist: Bool { return !np.title.isEmpty && (np.app == "Music" || np.app == "Spotify") }

    func togglePlaylistPanel() {
        if playlistPanel {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { playlistPanel = false }
            return
        }
        let app = np.app
        playlists = []
        playlistNote = "Loading playlists…"
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { soundPanel = false; playlistPanel = true }
        if app == "Music" {
            DispatchQueue.global().async {
                let names = Music.musicPlaylists()
                let containing = Music.playlistsContainingCurrentTrack(names)
                DispatchQueue.main.async {
                    self.playlists = names.map { PlaylistItem(id: $0, name: $0, containsSong: containing.contains($0)) }
                    self.playlistNote = names.isEmpty ? "No playlists found" : ""
                }
            }
        } else {
            if !Spotify.connected || !Spotify.canPlaylist {
                playlistNote = "Press Connect again in Settings > Music to allow playlists"
                return
            }
            Spotify.myPlaylists { list in
                let uri = Music.spotifyURI()
                Spotify.playlistsContaining(list.map { $0.0 }, uri: uri) { containing in
                    self.playlists = list.map { PlaylistItem(id: $0.0, name: $0.1, containsSong: containing.contains($0.0)) }
                    self.playlistNote = list.isEmpty ? "No playlists you can add to" : ""
                }
            }
        }
    }

    func togglePlaylistMembership(_ p: PlaylistItem) {
        let app = np.app
        let title = np.title
        let removing = p.containsSong
        withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) { playlistPanel = false }
        func result(_ ok: Bool, _ hint: String) {
            if ok {
                self.playlists = self.playlists.map { item in
                    item.id == p.id ? PlaylistItem(id: item.id, name: item.name, containsSong: !removing) : item
                }
                toast(removing ? "minus" : "text.badge.plus", (removing ? "Removed from " : "Added to ") + p.name, title)
            }
            else { toast("exclamationmark.triangle.fill", removing ? "Couldn't remove it" : "Couldn't add it", hint, sound: "none", seconds: 4) }
        }
        if app == "Music" {
            DispatchQueue.global().async {
                let ok = removing ? Music.removeFromMusicPlaylist(p.name) : Music.addToMusicPlaylist(p.name)
                DispatchQueue.main.async { result(ok, removing ? "The song may already have been removed" : "Add the song to your library first") }
            }
        } else {
            DispatchQueue.global().async {
                let uri = Music.spotifyURI()
                if !uri.hasPrefix("spotify:track:") {
                    DispatchQueue.main.async { result(false, "Spotify didn't share this song's address") }
                    return
                }
                if removing {
                    Spotify.removeFromPlaylist(p.id, uri) { ok in result(ok, "Press Connect again in Settings > Music") }
                } else {
                    Spotify.addToPlaylist(p.id, uri) { ok in result(ok, "Press Connect again in Settings > Music") }
                }
            }
        }
    }
}
