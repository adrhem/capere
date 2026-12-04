import SwiftUI
import UIKit

/// Capere in the share sheet's app row (plan D2): the same save as the "Save to Capere" action, with a checkmark (or a
/// cross, when it couldn't save) that closes itself.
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
    @State private var saved: Bool?

    var body: some View {
        VStack(spacing: 12) {
            if let saved {
                Image(systemName: saved ? "checkmark.circle.fill" : "xmark.circle.fill")
                    .font(.system(size: 64))
                    .foregroundStyle(saved ? AnyShapeStyle(.tint) : AnyShapeStyle(.red))
                Text(saved ? "Saved" : "Couldn't Save")
                    .font(.headline)
            } else {
                ProgressView()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(Accent.saved.color)
        .task {
            let saved = await Saver.save(items)
            self.saved = saved
            // A failure stays longer, so it's read.
            try? await Task.sleep(for: .milliseconds(saved ? 600 : 1500))
            done()
        }
    }
}
