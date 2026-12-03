import Foundation

/// "Save to Capere" in the share sheet (plan D2). For now it accepts the request and saves nothing: Phase 1 makes it
/// save, and decides between this handler without UI and a view with a checkmark.
final class ActionRequestHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        context.completeRequest(returningItems: nil)
    }
}
