import CapereKit
import SwiftUI

/// The accent color (plan D7): a preset, saved by name in the App Group's `UserDefaults` so the share extension uses it
/// too. Compiled into the app and the share extension.
enum Accent: String, CaseIterable, Identifiable {
    case blue, indigo, purple, pink, red, orange, green, teal

    static let key = "accent"
    static let `default` = Accent.blue

    var id: Self { self }

    var color: Color {
        switch self {
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .red: .red
        case .orange: .orange
        case .green: .green
        case .teal: .teal
        }
    }

    var name: LocalizedStringResource {
        switch self {
        case .blue: "Blue"
        case .indigo: "Indigo"
        case .purple: "Purple"
        case .pink: "Pink"
        case .red: "Red"
        case .orange: "Orange"
        case .green: "Green"
        case .teal: "Teal"
        }
    }

    /// The saved accent, for code outside a view (the share extension).
    static var saved: Accent {
        AppGroup.defaults.string(forKey: key).flatMap(Accent.init(rawValue:)) ?? .default
    }
}
