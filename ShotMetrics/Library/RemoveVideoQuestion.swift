import ShotMetricsCore
import SwiftUI

/// Asks before the video of a run is removed, because it may be the only copy.
struct RemoveVideoQuestion: ViewModifier {
    @Binding var session: Session?
    let store: SessionStore
    let failed: (any Error) -> Void

    func body(content: Content) -> some View {
        content.alert(
            "Remove the video?", isPresented: Binding { session != nil } set: { if !$0 { session = nil } }, presenting: session
        ) { session in
            Button("Remove the video", role: .destructive) {
                do { try store.removeVideo(of: session) } catch { failed(error) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { session in
            Text(verbatim: message(session))
        }
    }

    private func size(of session: Session) -> String {
        Int64((try? store.folders.size(of: session.id)) ?? 0).formatted(.byteCount(style: .file))
    }

    /// Everything that is lost has to be told, also what isn't in Photos.
    private func message(_ session: Session) -> String {
        let name = session.record.listName, size = size(of: session)
        var parts = [String(localized: "“\(name)” keeps its times, scores and notes, and \(size) is freed.")]
        if (try? store.folders.voices(of: session.id).isEmpty) == false {
            parts.append(String(localized: "Its spoken comments are deleted, and are nowhere else."))
        }
        if store.hasComparisons(session) { parts.append(String(localized: "Its comparisons are removed too.")) }
        parts.append(String(localized: """
            This can't be undone, so check first that you have the video in Photos if you want to keep it.
            """))
        return parts.joined(separator: " ")
    }
}
