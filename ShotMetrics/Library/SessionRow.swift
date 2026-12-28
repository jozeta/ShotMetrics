import ShotMetricsCore
import SwiftUI

/// One run in the library. The row and its menu are two buttons: inside a link, the menu would open the run instead.
struct SessionRow<Actions: View>: View {
    let session: Session
    let store: SessionStore
    let open: () -> Void
    @ViewBuilder let actions: Actions
    @State private var bytes: Int?

    var body: some View {
        let record = session.record
        HStack(spacing: 0) {
            Button(action: open) { summary(record) }
                .buttonStyle(.plain)
                .accessibilityIdentifier("session")
            Menu {
                actions
            } label: {
                Label("More", systemImage: "ellipsis").labelStyle(.iconOnly).frame(width: 44, height: 64).contentShape(.rect)
            }
            .buttonStyle(.borderless)
            .accessibilityIdentifier("session-actions")
        }
        .task(id: session.id) { bytes = await store.storageUsed(by: session.id) }
    }

    private func summary(_ record: RunRecord) -> some View {
        HStack(spacing: 12) {
            SessionThumbnail(id: session.id, folders: store.folders)
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: record.listName).font(.headline).lineLimit(1)
                if let about = about(record) { Text(verbatim: about).lineLimit(1) }
                SessionResult(result: record.result)
                FittingRow(spacing: 10) {
                    if record.name != nil || record.stage != nil { Text(verbatim: record.date.dayAndTime) }
                    if session.videoIsRemoved {
                        Text("Video removed")
                    } else if let bytes {
                        Text(Int64(bytes), format: .byteCount(style: .file))
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
                if !record.tags.isEmpty { tags(record.tags) }
                if session.wasRecovered {
                    Label("Recovered recording", systemImage: "arrow.counterclockwise").foregroundStyle(.secondary)
                }
            }
            .font(.footnote)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .contentShape(.rect)
    }

    private func tags(_ tags: [String]) -> some View {
        HStack(spacing: 6) {
            ForEach(tags.prefix(3), id: \.self) { tag in
                Text(verbatim: tag)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Theme.selection, in: .capsule)
            }
            if tags.count > 3 { Text(verbatim: "+\(tags.count - 3)").foregroundStyle(.secondary) }
        }
        .font(.caption)
    }

    /// What the name doesn't already tell. The date has a line of its own.
    private func about(_ record: RunRecord) -> String? {
        let drill = record.title.isEmpty ? "" : record.drill
        let parts = [record.shooter, drill, record.division?.rawValue ?? ""].filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: ", ")
    }
}

/// The numbers of a run, in one line.
struct SessionResult: View {
    let result: RunResult

    var body: some View {
        if let total = result.total {
            FittingRow(spacing: 10) {
                Text(verbatim: "\(total.localizedText) s").fontWeight(.semibold)
                Text("Shots: \(result.shots)")
                // An unfinished score isn't a result.
                if result.isScoreComplete, let hitFactor = result.hitFactor {
                    let text = hitFactor.formatted(.number.precision(.fractionLength(2)))
                    // As shooters write it, and in full for VoiceOver.
                    Text("HF \(text)").foregroundStyle(Theme.accent).accessibilityLabel("Hit factor \(text)")
                }
            }
            .monospacedDigit()
            .lineLimit(1)
        } else {
            Text("No times yet").foregroundStyle(.secondary)
        }
    }
}

extension RunRecord {
    /// The stage first, because that is what tells the runs of a match apart.
    var listName: String {
        guard let stage else { return name ?? date.dayAndTime }
        let label = String(localized: "Stage \(stage)")
        return name.map { "\(label): \($0)" } ?? label
    }
}

extension Date {
    /// With a 24-hour clock, whatever the phone is set to.
    var dayAndTime: String {
        formatted(.dateTime.year().month().day()) + " " + formatted(.verbatim(
            "\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits)",
            timeZone: .current, calendar: .current
        ))
    }
}
