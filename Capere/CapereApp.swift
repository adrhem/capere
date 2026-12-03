import SwiftUI

@main
struct CapereApp: App {
    var body: some Scene {
        WindowGroup {
            NavigationStack {
                ContentUnavailableView(
                    "No Items",
                    systemImage: "doc.on.clipboard",
                    description: Text("Share text or an image and choose Save to Capere.")
                )
                .navigationTitle("Capere")
            }
        }
    }
}
