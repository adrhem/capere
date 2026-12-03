import Foundation

/// "Save to Capere" in the share sheet (plan D2), without UI: the sheet closes once the items are saved.
/// Phase 1 spike: compared with "Save to Capere ✓" (CapereActionUI), which shows a checkmark.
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
