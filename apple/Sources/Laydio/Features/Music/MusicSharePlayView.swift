#if os(iOS) && canImport(GroupActivities)
import SwiftUI
import GroupActivities
import UIKit

/// The SharePlay card on the Listen Together page: start listening together over FaceTime, or leave the call's session.
struct MusicSharePlaySection: View {
    @State private var share = MusicSharePlay.shared
    @State private var picking = false

    var body: some View {
        MusicPageSection("SharePlay", footnote: "Listen together on a FaceTime call, or choose people to call. Everyone on the call hears the same song at the same place, each from their own Laydio, and anyone can play, pause or skip. Nobody streams anyone else's audio.") {
            if share.isActive {
                MusicButtonRow(title: "Listening together", detail: Localized.string("%@ on the call.", String(share.participantCount)), button: "Leave", role: .destructive) { share.leave() }
            } else {
                MusicButtonRow(title: "Listen together with SharePlay", button: "Start…") {
                    Task {
                        // On a FaceTime call this starts at once; otherwise the system sheet chooses people.
                        if case .activationPreferred = await LaydioListenTogether().prepareForActivation() { await share.start() } else { picking = true }
                    }
                }
            }
        }
        .sheet(isPresented: $picking) { LaydioSharePlayPicker().ignoresSafeArea() }
    }
}

/// Apple's sheet for choosing people and starting a SharePlay call.
struct LaydioSharePlayPicker: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> GroupActivitySharingController {
        GroupActivitySharingController { LaydioListenTogether() }
    }
    func updateUIViewController(_ controller: GroupActivitySharingController, context: Context) {}
}
#endif
