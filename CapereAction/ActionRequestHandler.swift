import Foundation

/// "Save to Capere" in the share sheet (plan D2), without UI: the sheet closes once the items are saved.
/// Phase 1 spike: compared with the share extension (CapereShare), which shows Capere in the app row and a checkmark.
final class ActionRequestHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        // Neither type is Sendable, but ownership moves to the task: nothing here touches them after this line.
        nonisolated(unsafe) let items = context.inputItems as? [NSExtensionItem] ?? []
        nonisolated(unsafe) let context = context
        Task { @MainActor in
            await SpikeSaver.save(items)
            context.completeRequest(returningItems: nil)
        }
    }
}
