import ShotMetricsCore
import StoreKit
import SwiftUI

/// Why the user is asked to buy.
enum ProReason: Hashable, Identifiable {
    case feature(ProFeature)
    /// The free ones have been used.
    case limit(FreeAllowance)
    /// Opened from Settings.
    case curious

    var id: Self { self }
}

/// What ShotMetrics Pro adds, what it costs, and what stays free.
struct ProView: View {
    var store = ProStore.shared
    let reason: ProReason
    @Environment(\.dismiss) private var dismiss
    @Environment(\.purchase) private var purchase

    var body: some View {
        NavigationStack {
            List {
                Group {
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(verbatim: "ShotMetrics Pro").font(.title.weight(.bold)).accessibilityAddTraits(.isHeader)
                            Text(why)
                        }
                        .padding(.vertical, 4)
                    }
                    // Before the lists, so that the price is seen without scrolling.
                    Section { offer } footer: {
                        Text("Pay once. It isn't a subscription, and your family can share it.")
                    }
                    Section("Only in Pro") {
                        row("Trends over time", "chart.xyaxis.line")
                        row("Highlights of the shots you choose", "sparkles.rectangle.stack")
                        row("Speaking and drawing over a video", "mic")
                        row("Templates of your own", "square.grid.2x2")
                        row("Videos in 4K", "4k.tv")
                        row("Results as a table (CSV)", "tablecells")
                    }
                    Section {
                        row("Videos with the overlay", "timer", .overlayVideos)
                        row("Slow motion videos", "slowmo", .slowVideos)
                        row("Runs with times from a real timer", "stopwatch", .timerRuns)
                        row("Comparisons of two runs", "rectangle.split.2x1", .comparisons)
                        row("Matches", "trophy", .matches)
                        row("Pictures of your own in overlays", "photo", .pictures)
                        row("Videos without the ShotMetrics mark", "checkmark.seal")
                    } header: {
                        Text("Without limits in Pro")
                    } footer: {
                        Text("""
                            Filming, finding and correcting the shots, scores, statistics, videos without an overlay and results as a \
                            picture are free without limits. What you have already made can always be opened.
                            """)
                    }
                }
                .card()
            }
            .compactList()
            .background(Theme.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .task { await store.loadProduct() }
        .accessibilityIdentifier("pro")
    }

    private var why: LocalizedStringKey {
        switch reason {
        case .feature(.highlights): "Highlights are a part of Pro."
        case .feature(.trends): "Trends are a part of Pro."
        case .feature(.customTemplates): "Saving your own templates is a part of Pro. You can change the overlay of every video for free."
        case .feature(.comments): "Speaking and drawing over a video is a part of Pro."
        case .feature(.ultraHD): "Videos in 4K are a part of Pro. Up to 1080p is free."
        case .feature(.tables): "Sharing a table is a part of Pro. You can share the result as a picture for free."
        case .limit(.overlayVideos):
            "You have used your free videos with an overlay. Without the overlay you can export as many as you like."
        case .limit(.slowVideos): "You have used your free videos in slow motion. At the usual speed you can go on."
        case .limit(.timerRuns): "You have used your free runs with times from a timer. You can still correct the times by hand."
        case .limit(.comparisons): "You can have one comparison for free. Delete it to make another."
        case .limit(.matches): "You can have one match for free. Ungroup it to make another."
        case .limit(.pictures): "You can use one picture of your own for free, in as many videos as you like."
        case .curious: "For those who train often."
        }
    }

    /// - Parameter free: how many there are without Pro.
    private func row(_ title: LocalizedStringKey, _ image: String, _ free: FreeAllowance? = nil) -> some View {
        LabeledContent {
            if let free { Text("\(free.limit) free").font(.footnote) }
        } label: {
            Label { Text(title) } icon: { Image(systemName: image).foregroundStyle(Theme.accent) }
        }
        .frame(minHeight: 36)
    }

    @ViewBuilder private var offer: some View {
        if store.hasBought {
            Label("You have ShotMetrics Pro. Thank you!", systemImage: "checkmark.seal.fill").accessibilityIdentifier("has-pro")
        } else {
            Button {
                Task { await store.buy { try await purchase($0) } }
            } label: {
                Group {
                    if let product = store.product {
                        Text("Buy for \(product.displayPrice)")
                    } else {
                        Text("Buy")
                    }
                }
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 44)
            }
            .buttonStyle(.borderedProminent)
            .foregroundStyle(Theme.onAccent)
            .disabled(store.product == nil || isBusy)
            .accessibilityIdentifier("buy-pro")
            if store.product == nil {
                Text("The price shows when the App Store can be reached.").font(.footnote).foregroundStyle(.secondary)
            }
            Button("Restore a purchase") { Task { await store.restore() } }.frame(minHeight: 44).disabled(isBusy)
            message
        }
    }

    private var isBusy: Bool { [.buying, .restoring].contains(store.progress) }

    @ViewBuilder private var message: some View {
        switch store.progress {
        case .idle: EmptyView()
        case .buying, .restoring: ProgressView()
        case .waitingForApproval: Text("Waiting for approval. Pro opens by itself when the purchase is approved.").font(.footnote)
        case .nothingToRestore: Text("No purchase was found for this Apple Account.").font(.footnote)
        case .failed(let reason): Text("It didn't work: \(reason)").font(.footnote)
        }
    }
}

/// How many are left without Pro. Says nothing when there is no limit.
struct FreeLeft: View {
    var pro = ProStore.shared
    let allowance: FreeAllowance
    var kept = 0

    var body: some View {
        if let left = pro.entitlements.remaining(allowance, kept: kept) {
            Text("\(left) of \(allowance.limit) free left").accessibilityIdentifier("free-\(allowance.rawValue)")
        }
    }
}

/// Shares a table, or tells that it takes Pro.
struct ShareTable<Table: Transferable>: View {
    var pro = ProStore.shared
    let table: Table
    let name: String
    let title: LocalizedStringKey
    @Binding var needed: ProReason?

    var body: some View {
        if pro.entitlements.allows(.tables) {
            ShareLink(item: table, preview: SharePreview(name)) { label }
        } else {
            Button { needed = .feature(.tables) } label: { label }
        }
    }

    private var label: some View { Label(title, systemImage: "tablecells") }
}
