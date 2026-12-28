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
            let name = session.record.listName, size = size(of: session)
            if store.hasComparisons(session) {
                Text("""
                    “\(name)” keeps its times, scores and notes, and \(size) is freed. Its comparisons are removed too. This can't be \
                    undone, so check first that you have the video in Photos if you want to keep it.
                    """)
            } else {
                Text("""
                    “\(name)” keeps its times, scores and notes, and \(size) is freed. This can't be undone, so check first that you \
                    have the video in Photos if you want to keep it.
                    """)
            }
        }
    }

    private func size(of session: Session) -> String {
        Int64((try? store.folders.size(of: session.id)) ?? 0).formatted(.byteCount(style: .file))
    }
}
