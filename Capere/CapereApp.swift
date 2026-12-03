import CapereKit
import SwiftUI

@main
struct CapereApp: App {
    @AppStorage(Accent.key, store: AppGroup.defaults) private var accent = Accent.default

    var body: some Scene {
        WindowGroup {
            ClipboardView()
                .tint(accent.color)
        }
    }
}
