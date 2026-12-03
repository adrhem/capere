import Foundation

/// "Save to Capere" in the share sheet's actions (plan D2), without UI: the sheet closes once the items are saved.
final class ActionRequestHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        // Neither type is Sendable, but ownership moves to the task: nothing here touches them after this line.
        nonisolated(unsafe) let items = context.inputItems as? [NSExtensionItem] ?? []
        nonisolated(unsafe) let context = context
        Task { @MainActor in
            await Saver.save(items)
            context.completeRequest(returningItems: nil)
        }
    }
}
