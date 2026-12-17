import Foundation

/// The shared folder the app and its widgets both can see.
///
/// Sideloading tools sometimes rename App Group IDs when re-signing, so besides
/// the ID in Info.plist we also look at the groups the install was actually
/// provisioned with (embedded.mobileprovision). Copied from UnboxR.
enum AppGroup {
    static let defaultIdentifier = "group.app.habittracker"

    static let identifier: String? = {
        var candidates: [String] = []
        if let fromPlist = Bundle.main.object(forInfoDictionaryKey: "AppGroupIdentifier") as? String {
            candidates.append(fromPlist)
        }
        candidates.append(contentsOf: provisionedGroups())
        candidates.append(defaultIdentifier)
        return candidates.first {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) != nil
        }
    }()

    static var container: URL? {
        identifier.flatMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }
    }

    /// Where the habits file lives: the App Group if there is one, otherwise the
    /// app's own Application Support folder (widgets then can't see the data).
    static var dataDirectory: URL {
        if let container { return container.appendingPathComponent("Data", isDirectory: true) }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Data", isDirectory: true)
    }

    static var isShared: Bool { container != nil }

    private static func provisionedGroups() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex)
        else { return [] }
        let plistData = data[start.lowerBound..<end.upperBound]
        guard let plist = try? PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any],
              let entitlements = plist["Entitlements"] as? [String: Any],
              let groups = entitlements["com.apple.security.application-groups"] as? [String]
        else { return [] }
        return groups
    }
}
