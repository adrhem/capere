import CapereKit
import Foundation
import UniformTypeIdentifiers
import os

/// Phase 1 spike (plan D2): saves whatever the share sheet hands over into `Spike/` in the App Group container, and
/// appends what it saw to `Spike/log.txt`: the types each attachment offers, the file saved, the time it took and the
/// memory left. Throwaway: Phase 2's store replaces it. Shared by both spike extensions (with and without UI).
@MainActor
enum SpikeSaver {
    static func save(_ items: [NSExtensionItem]) async {
        guard let folder = AppGroup.containerURL()?.appending(path: "Spike", directoryHint: .isDirectory) else {
            return
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let providers = items.flatMap { $0.attachments ?? [] }
        let stamp = Int(Date.now.timeIntervalSince1970 * 1000)
        var log =
            "\(Date.now.formatted(date: .numeric, time: .standard)) · \(providers.count) attachment(s) · \(freeMemory())\n"
        for (index, provider) in providers.enumerated() {
            let start = ContinuousClock.now
            let result: String
            do {
                result = try await save(provider, to: folder, name: "\(stamp)-\(index)")
            } catch {
                result = "FAILED: \(error.localizedDescription)"
            }
            let elapsed = start.duration(to: .now).formatted(.units(allowed: [.milliseconds]))
            log += "  [\(index)] \(provider.registeredTypeIdentifiers.joined(separator: ", "))\n"
            log += "      → \(result) · \(elapsed) · \(freeMemory())\n"
        }
        append(log, to: folder.appending(path: "log.txt"))
    }

    private static func save(_ provider: NSItemProvider, to folder: URL, name: String) async throws -> String {
        let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
        if let image = types.first(where: { $0.conforms(to: .image) }) {
            return try await saveImage(provider, type: image, to: folder, name: name)
        }
        let string: String
        if types.contains(where: { $0.conforms(to: .plainText) }) {
            string = try await load(String.self, from: provider)
        } else if types.contains(.url) {
            string = try await load(URL.self, from: provider).absoluteString
        } else {
            return "skipped (no text, URL or image)"
        }
        try Data(string.utf8).write(to: folder.appending(path: "\(name).txt"), options: .atomic)
        return "\(name).txt (\(string.count) characters)"
    }

    /// Copies the file the app hands over, never decoding it (an extension's memory limit is tight). When an app offers
    /// no file (an in-memory image), its data representation is written instead.
    private static func saveImage(_ provider: NSItemProvider, type: UTType, to folder: URL, name: String) async throws
        -> String
    {
        do {
            let saved = try await copyFile(provider, type: type, to: folder, name: name)
            let size = (try? saved.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            return "\(saved.lastPathComponent) (file, \(size.formatted(.byteCount(style: .file))))"
        } catch {
            let fileError = error.localizedDescription
            let data = try await withCheckedThrowingContinuation { continuation in
                _ = provider.loadDataRepresentation(for: type) { data, error in
                    if let data {
                        continuation.resume(returning: data)
                    } else {
                        continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                    }
                }
            }
            let file = "\(name).\(type.preferredFilenameExtension ?? "img")"
            try data.write(to: folder.appending(path: file), options: .atomic)
            return "\(file) (data, \(data.count.formatted(.byteCount(style: .file))); no file: \(fileError))"
        }
    }

    /// `loadObject(ofClass:)` as async, for the Swift types bridged to an `NSItemProviderReading` class (String, URL).
    private static func load<T: _ObjectiveCBridgeable & Sendable>(_: T.Type, from provider: NSItemProvider)
        async throws -> T where T._ObjectiveCType: NSItemProviderReading
    {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadObject(ofClass: T.self) { value, error in
                if let value {
                    continuation.resume(returning: value)
                } else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                }
            }
        }
    }

    /// The file only exists inside the completion handler, so it's copied there.
    private static func copyFile(_ provider: NSItemProvider, type: UTType, to folder: URL, name: String) async throws
        -> URL
    {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, error in
                guard let url else {
                    return continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                }
                let ext = url.pathExtension.isEmpty ? type.preferredFilenameExtension ?? "img" : url.pathExtension
                let destination = folder.appending(path: "\(name).\(ext.lowercased())")
                do {
                    try FileManager.default.copyItem(at: url, to: destination)
                    continuation.resume(returning: destination)
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    private static func freeMemory() -> String {
        "\(os_proc_available_memory() / 1_048_576) MB free"
    }

    private static func append(_ text: String, to url: URL) {
        let data = Data(text.utf8)
        guard let handle = try? FileHandle(forWritingTo: url) else {
            try? data.write(to: url)
            return
        }
        defer { try? handle.close() }
        _ = try? handle.seekToEnd()
        try? handle.write(contentsOf: data)
    }
}
