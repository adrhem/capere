import Foundation

/// *Delete Items After* (plan D5): how long an unpinned item lives, counted from when it was saved. Stored by its raw
/// value in the App Group's `UserDefaults` under `Retention.key`, so the extension prunes with the same setting.
public enum Retention: String, CaseIterable, Sendable {
    case fifteenMinutes, oneHour, oneDay, never

    public static let key = "retention"
    public static let `default` = Retention.never

    public var interval: TimeInterval? {
        switch self {
        case .fifteenMinutes: 15 * 60
        case .oneHour: 60 * 60
        case .oneDay: 24 * 60 * 60
        case .never: nil
        }
    }

    /// The setting saved in `defaults`, or the default (Never) when there is none.
    public init(from defaults: UserDefaults) {
        self = defaults.string(forKey: Self.key).flatMap(Retention.init(rawValue:)) ?? .default
    }

    /// Pinned items never expire.
    public func hasExpired(_ item: Item, now: Date) -> Bool {
        guard let interval, !item.isPinned else { return false }
        return now.timeIntervalSince(item.date) >= interval
    }
}
