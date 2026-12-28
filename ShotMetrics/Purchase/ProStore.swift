import Foundation
import Observation
import os
import ShotMetricsCore
import StoreKit

/// The one-time purchase, and what it opens. The rules themselves are in `Entitlements`.
@MainActor
@Observable
final class ProStore {
    static let productID = "app.shotmetrics.pro"

    enum Progress: Equatable {
        case idle, buying, restoring
        /// Somebody else has to approve it, such as a parent. It can take days.
        case waitingForApproval
        case nothingToRestore
        case failed(String)
    }

    static let shared: ProStore = {
        #if DEBUG
        // Builds from Xcode have no App Store to buy from, so everything is open there unless a test asks for the free version.
        let arguments = ProcessInfo.processInfo.arguments
        let isFree = arguments.contains("--free-version") || UserDefaults.standard.bool(forKey: triesFreeVersionKey)
        return ProStore(isOpen: !isFree, count: nil)
        #else
        return ProStore()
        #endif
    }()

    private(set) var progress = Progress.idle
    /// `nil` until the App Store has answered.
    private(set) var product: Product?
    private(set) var hasBought = false
    /// Until the phone has been asked, nobody is told that they haven't paid.
    private var isChecked = false
    private var isOpen: Bool
    private var used: [FreeAllowance: Int] = [:]
    private let count: FreeCount?
    private var listener: Task<Void, Never>?
    private let log = Logger(subsystem: "app.shotmetrics", category: "purchase")

    /// - Parameter count: where what is free a few times is counted. `nil` forgets them.
    init(isOpen: Bool = false, count: FreeCount? = .keychain()) {
        self.isOpen = isOpen
        self.count = count
        for allowance in FreeAllowance.allCases where allowance.isCountedInTotal { used[allowance] = count?.of(allowance).read() }
    }

    var entitlements: Entitlements {
        Entitlements(hasPro: isOpen || hasBought || !isChecked, used: used)
    }

    /// Call when the app starts. Purchases can also be made or approved outside the app, so it goes on listening.
    func start() async {
        // Nothing to ask the App Store about.
        guard !isOpen else { return }
        if listener == nil {
            listener = Task { [weak self] in
                for await update in Transaction.updates {
                    if case .verified(let transaction) = update { await transaction.finish() }
                    await self?.refresh()
                }
            }
        }
        await refresh()
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    /// Works without a network, from what the phone remembers. A refund takes the purchase away.
    func refresh() async {
        var found = false
        for await result in Transaction.currentEntitlements {
            // Only what Apple has signed counts.
            if case .verified(let transaction) = result, transaction.productID == Self.productID { found = true }
        }
        hasBought = found
        isChecked = true
        if found, progress == .waitingForApproval { progress = .idle }
    }

    func loadProduct() async {
        guard product == nil else { return }
        do {
            product = try await Product.products(for: [Self.productID]).first
        } catch {
            log.error("The product could not be loaded: \(error.localizedDescription)")
        }
    }

    /// - Parameter purchase: shows Apple's own purchase sheet.
    func buy(_ purchase: (Product) async throws -> Product.PurchaseResult) async {
        guard let product, progress != .buying, progress != .restoring else { return }
        progress = .buying
        do {
            switch try await purchase(product) {
            case .success(.verified(let transaction)):
                await transaction.finish()
                await refresh()
                progress = .idle
            case .success(.unverified(_, let error)):
                progress = .failed(error.localizedDescription)
            case .pending:
                progress = .waitingForApproval
            case .userCancelled:
                progress = .idle
            @unknown default:
                progress = .idle
            }
        } catch {
            progress = .failed(error.localizedDescription)
        }
    }

    /// Asks the App Store again, for a new phone or a reinstalled app.
    func restore(sync: () async throws -> Void = AppStore.sync) async {
        guard progress != .buying, progress != .restoring else { return }
        progress = .restoring
        do {
            try await sync()
            await refresh()
            progress = hasBought ? .idle : .nothingToRestore
        } catch StoreKitError.userCancelled {
            progress = .idle
        } catch {
            progress = .failed(error.localizedDescription)
        }
    }

    /// Call when it is done, so that nothing is lost by trying.
    func count(_ allowance: FreeAllowance) {
        guard !entitlements.hasPro, allowance.isCountedInTotal else { return }
        let new = (used[allowance] ?? 0) + 1
        used[allowance] = new
        count?.of(allowance).save(new)
    }

    #if DEBUG
    /// Shows what somebody without Pro sees, in a build from Xcode.
    static let triesFreeVersionKey = "triesFreeVersion"

    func tryFreeVersion(_ isFree: Bool) async {
        isOpen = !isFree
        used = [:]
        await start()
    }
    #endif
}
