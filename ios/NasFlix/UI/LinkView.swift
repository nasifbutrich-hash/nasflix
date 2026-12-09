import SwiftUI

/**
 * Settings → Playback → Play a link: an address typed in plays here. For a film on this network (a
 * NAS, a router's disk), a file a site serves directly, or anything else that answers with the video
 * itself rather than a page with a player in it.
 */
struct PlayLinkView: View {
    @Environment(Stremio.self) private var stremio
    @State private var link = ""

    var body: some View {
        List {
            Section {
                TextField("https://…/film.mkv", text: $link)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .onSubmit { play() }
                Button("Play It") { play() }
                    .disabled(link.trimmingCharacters(in: .whitespaces).isEmpty)
            } footer: {
                Text("The address has to serve the video itself: an .mkv, .mp4, .m3u8…, not a web page with a player in it.")
            }
        }
        .navigationTitle("Play a Link")
        .onDisappear { link = "" }
    }

    private func play() {
        guard !link.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        stremio.playLink(link)
    }
}
