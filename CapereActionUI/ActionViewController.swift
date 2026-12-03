import SwiftUI
import UIKit

/// Phase 1 spike (plan D2): "Save to Capere ✓", the same save as "Save to Capere" with a checkmark that closes itself.
/// Throwaway: the variant that loses the comparison is deleted at the end of the phase.
final class ActionViewController: UIViewController {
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
        .task {
            await SpikeSaver.save(items)
            saved = true
            try? await Task.sleep(for: .milliseconds(600))
            done()
        }
    }
}
