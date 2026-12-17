import Foundation
import Observation
import StoreKit

/// The one-time Pro unlock, through StoreKit 2.
///
/// The product has to be created in App Store Connect before it can be bought
/// (a later step that waits for Sudip's yes). Until then `product` stays nil and
/// the paywall says the purchase isn't set up. Sideloaded test builds are built
/// with the SIDELOAD flag and get a test switch instead; StoreKit never turns Pro
/// off in those builds, so the switch sticks.
@MainActor
@Observable
final class ProStore {
    static let shared = ProStore()
    static let productID = "app.habittracker.pro"

    enum State: Equatable {
        case loading, ready, unavailable, purchasing, pending
        case failed(String)
    }

    private(set) var product: Product?
    private(set) var state: State = .loading

    static var isTestBuild: Bool {
        #if SIDELOAD
        return true
        #else
        return false
        #endif
    }

    @ObservationIgnored private var updates: Task<Void, Never>?

    /// At launch: listen for purchases made elsewhere (another device, Ask to Buy,
    /// refunds), load the product and check what's owned.
    func start() {
        guard updates == nil, !AppModel.isScreenshotMode else { return }
        updates = Task.detached {
            for await result in Transaction.updates {
                if case .verified(let transaction) = result {
                    await transaction.finish()
                }
                await ProStore.shared.refreshEntitlement()
            }
        }
        Task {
            await load()
            await refreshEntitlement()
        }
    }

    func load() async {
        do {
            product = try await Product.products(for: [Self.productID]).first
            state = product == nil ? .unavailable : .ready
        } catch {
            state = .unavailable
        }
    }

    func refreshEntitlement() async {
        var owned = false
        for await result in Transaction.currentEntitlements {
            if case .verified(let transaction) = result,
               transaction.productID == Self.productID,
               transaction.revocationDate == nil {
                owned = true
            }
        }
        if owned {
            AppModel.shared.setPro(true)
        } else if !Self.isTestBuild {
            AppModel.shared.setPro(false)
        }
    }

    func purchase() async {
        guard let product else { return }
        state = .purchasing
        do {
            switch try await product.purchase() {
            case .success(let verification):
                if case .verified(let transaction) = verification {
                    await transaction.finish()
                    AppModel.shared.setPro(true)
                    state = .ready
                } else {
                    state = .failed("The App Store couldn't confirm the purchase.")
                }
            case .pending:
                state = .pending
            case .userCancelled:
                state = .ready
            @unknown default:
                state = .ready
            }
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func restore() async {
        try? await AppStore.sync()
        await refreshEntitlement()
    }
}
