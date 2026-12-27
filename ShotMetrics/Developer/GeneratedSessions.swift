#if DEBUG
import Foundation
import ShotMetricsCore

/// Made-up runs, to see how the library and the trends work when there are many. Always the same ones.
enum GeneratedSessions {
    @MainActor
    static func add(_ count: Int, to store: SessionStore) throws {
        let audio = AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)
        let sample = ProcessInfo.processInfo.arguments.firstIndex(of: "--video-for-generated").flatMap { flag in
            ProcessInfo.processInfo.arguments.dropFirst(flag + 1).first
        }
        for number in 0..<count {
            let date = Date(timeIntervalSince1970: 1_798_000_000 - Double(number) * 90_000)
            let session: Session
            if let sample {
                let copy = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).mov")
                try FileManager.default.copyItem(at: URL(filePath: sample), to: copy)
                session = try store.addVideo(copy, filmedAt: date)
            } else {
                session = try store.createSession(createdAt: date)
            }
            var document = SessionDocument()
            document.audio = audio
            document.markers.setBeep(at: audio.position(atAssetSeconds: 1))
            // Slowly getting faster, with some better and worse days.
            let pace = 1 + Double(number % count) / Double(count) * 0.4 + Double((number * 7) % 5) * 0.03
            for shot in 0..<6 {
                let id = document.markers.addShot(at: audio.position(atAssetSeconds: 1 + pace * (1.4 + Double(shot) * 0.28)))
                // Every fifth run isn't fully scored.
                if number % 5 != 4 || shot < 3 { document.markers.setScore((number + shot) % 4 == 0 ? .charlie : .alpha, for: id) }
            }
            try store.save(
                document, division: Division.allCases[number % 3],
                names: RunNames(shooter: ["Kim", "Robin", "Sam"][number % 3], drill: ["Bill drill", "El Presidente"][number % 2]),
                to: session
            )
            var details = SessionDetails(session)
            details.tags = number % 4 == 0 ? ["Match"] : ["Training", "Indoors"]
            try store.save(details, to: session)
        }
    }
}
#endif
