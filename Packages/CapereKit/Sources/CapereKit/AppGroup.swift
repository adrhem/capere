import Foundation

/// The App Group the app and the action extension share (plan D3, D8). Its ID comes from each target's Info.plist
/// (`AppGroup`, set from `APP_GROUP` in the xcconfig), so no code hardcodes it and a contributor changes only their
/// bundle ID.
public enum AppGroup {
    /// The group's ID, or nil when the bundle has no `AppGroup` key.
    public static func identifier(in bundle: Bundle = .main) -> String? {
        bundle.object(forInfoDictionaryKey: "AppGroup") as? String
    }

    /// The shared container, or nil when the bundle has no group or its entitlements don't grant it.
    public static func containerURL(in bundle: Bundle = .main) -> URL? {
        identifier(in: bundle).flatMap {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }
    }

    /// The group's preferences (plan D4), read by the app and the extension; the standard ones without a group.
    public static var defaults: UserDefaults {
        UserDefaults(suiteName: identifier()) ?? .standard
    }
}
