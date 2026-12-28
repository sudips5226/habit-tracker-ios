import Foundation
import Observation
import StoreKit

/// The one-time Pro unlock, through StoreKit 2.
///
/// The product has to be created in App Store Connect before it can be bought
/// (a later step that waits for Sudip's yes). Until then `product` stays nil and
/// the paywall says the purchase isn't set up.
///
/// A "Pro for testing" switch shows in two kinds of test build, and StoreKit
/// never turns Pro off while it shows, so the switch sticks:
/// - sideloaded builds, compiled with the SIDELOAD flag;
/// - TestFlight builds compiled with the TESTFLIGHT_PRO_SWITCH flag, and only
///   while the app runs from TestFlight (StoreKit's sandbox). The build sent to
///   App Review is uploaded without the flag, and even a flagged build never
///   shows the switch when installed from the App Store.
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

    static var isSideloadBuild: Bool {
        #if SIDELOAD
        return true
        #else
        return false
        #endif
    }

    static var mayShowTestFlightSwitch: Bool {
        #if TESTFLIGHT_PRO_SWITCH
        return true
        #else
        return false
        #endif
    }

    /// Whether the "Pro for testing" switch shows. See the type's comment.
    private(set) var testSwitchAvailable = ProStore.isSideloadBuild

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
            await checkForTestFlight()
            await load()
            await refreshEntitlement()
        }
    }

    /// TestFlight installs run in StoreKit's sandbox; App Store installs run in production.
    private func checkForTestFlight() async {
        guard Self.mayShowTestFlightSwitch, !testSwitchAvailable else { return }
        if let result = try? await AppTransaction.shared {
            let environment: AppStore.Environment
            switch result {
            case .verified(let transaction): environment = transaction.environment
            case .unverified(let transaction, _): environment = transaction.environment
            }
            testSwitchAvailable = environment == .sandbox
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
        } else if !testSwitchAvailable {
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
