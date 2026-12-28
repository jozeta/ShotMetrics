import ShotMetricsCore
import StoreKit
import SwiftUI

/// Why the user is asked to buy.
enum ProReason: Hashable, Identifiable {
    case feature(ProFeature)
    case overlayExports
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
                    Section {
                        row("Videos with overlay, as many as you like", "infinity")
                        row("Compare two runs in one video", "rectangle.split.2x1")
                        row("Highlights of the shots you choose", "sparkles.rectangle.stack")
                        row("Trends over time", "chart.xyaxis.line")
                        row("Templates of your own", "square.grid.2x2")
                    } footer: {
                        Text("Filming, times, editing, scores, matches and videos without an overlay are free, and so is slow motion.")
                    }
                    Section { offer } footer: {
                        Text("Pay once. It isn't a subscription, and your family can share it.")
                    }
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .task { await store.loadProduct() }
        .accessibilityIdentifier("pro")
    }

    private var why: LocalizedStringKey {
        switch reason {
        case .feature(.comparison): "Comparing runs is a part of Pro."
        case .feature(.highlights): "Highlights are a part of Pro."
        case .feature(.trends): "Trends are a part of Pro."
        case .feature(.customTemplates): "Saving your own templates is a part of Pro. You can change the overlay of every video for free."
        case .overlayExports: "You have used your free videos with an overlay. Without the overlay you can export as many as you like."
        case .curious: "For those who train often."
        }
    }

    private func row(_ title: LocalizedStringKey, _ image: String) -> some View {
        Label { Text(title) } icon: { Image(systemName: image).foregroundStyle(Theme.accent) }.frame(minHeight: 36)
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

/// Shows the content if it is free or paid for, and otherwise what it takes. Changes by itself after a purchase.
struct ProGate<Content: View>: View {
    var store = ProStore.shared
    let feature: ProFeature
    @ViewBuilder let content: () -> Content

    var body: some View {
        if store.entitlements.allows(feature) { content() } else { ProView(store: store, reason: .feature(feature)) }
    }
}
