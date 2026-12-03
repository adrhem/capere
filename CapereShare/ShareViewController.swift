import SwiftUI
import UIKit

/// Phase 1 spike (plan D2): Capere in the share sheet's app row (a share extension), the same save as the "Save to Capere"
/// action, with a checkmark that closes itself.
/// The end of Phase 1 decides whether it ships next to the action, replaces it or is deleted.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        let host = UIHostingController(
            rootView: SavingView(items: items) { [weak self] in
                self?.extensionContext?.completeRequest(returningItems: nil)
            })
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }
}

private struct SavingView: View {
    let items: [NSExtensionItem]
    let done: () -> Void
    @State private var saved = false

    var body: some View {
        VStack(spacing: 12) {
            if saved {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(.tint)
                Text("Saved")
                    .font(.headline)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(Accent.saved.color)
        .task {
            await Saver.save(items)
            saved = true
            try? await Task.sleep(for: .milliseconds(600))
            done()
        }
    }
}
