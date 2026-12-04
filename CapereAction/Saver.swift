import CapereKit
import Foundation
import os

/// Saves what the share sheet hands over to the store (plan D2), then prunes expired items (plan D5). Shared by the
/// action and the share extension.
@MainActor
enum Saver {
    /// Whether it saved something and nothing failed: an app that shares only what Capere can't read (a PDF) saved nothing.
    @discardableResult
    static func save(_ items: [NSExtensionItem]) async -> Bool {
        guard let store = Store.shared() else { return false }
        let providers = items.flatMap { $0.attachments ?? [] }
        let now = Date.now
        var log = DebugLog(count: providers.count)
        var saved = false
        var failed = false
        for (index, provider) in providers.enumerated() {
            let start = ContinuousClock.now
            let result: Result<Item?, any Error>
            do {
                // One millisecond apart, so several items keep the order they were shared in, the first on top.
                result = .success(try await store.save(provider, now: now.addingTimeInterval(-Double(index) / 1000)))
            } catch {
                result = .failure(error)
            }
            log.add(provider, result, since: start)
            switch result {
            case .success(let item): saved = saved || item != nil
            case .failure: failed = true
            }
        }
        store.prune(now: now, retention: Retention(from: AppGroup.defaults))
        log.write(to: store)
        return saved && !failed
    }
}

/// Debug builds only: what each app hands over (its types, the file type and size, the time and the memory left; never
/// the content), appended to `extension-log.txt` in the container and shown in Settings.
struct DebugLog {
    #if DEBUG
        private var text: String

        init(count: Int) {
            text =
                "\(Date.now.formatted(date: .numeric, time: .standard)) · \(count) attachment(s) · \(Self.memory())\n"
        }

        mutating func add(
            _ provider: NSItemProvider, _ result: Result<Item?, any Error>, since start: ContinuousClock.Instant
        ) {
            let outcome =
                switch result {
                // The extension and size only: even part of the hash could give away a short PIN.
                case .success(let item?): ".\(item.url.pathExtension) (\(Self.size(item.url)))"
                case .success(nil): "skipped (no text, URL or image)"
                case .failure(let error): "FAILED: \(error.localizedDescription)"
                }
            let elapsed = start.duration(to: .now).formatted(.units(allowed: [.milliseconds]))
            text += "  \(provider.registeredTypeIdentifiers.joined(separator: ", "))\n"
            text += "    → \(outcome) · \(elapsed) · \(Self.memory())\n"
        }

        func write(to store: Store) {
            let url = store.root.appending(path: Self.fileName)
            guard let handle = try? FileHandle(forWritingTo: url) else {
                try? Data(text.utf8).write(to: url)
                return
            }
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: Data(text.utf8))
        }

        static let fileName = "extension-log.txt"

        private static func memory() -> String { "\(os_proc_available_memory() / 1_048_576) MB free" }

        private static func size(_ url: URL) -> String {
            ((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0).formatted(.byteCount(style: .file))
        }
    #else
        init(count: Int) {}
        mutating func add(_: NSItemProvider, _: Result<Item?, any Error>, since: ContinuousClock.Instant) {}
        func write(to: Store) {}
    #endif
}
