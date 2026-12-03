import CapereKit
import Foundation
import ImageIO
import UIKit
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
        let via: String
        if let text = types.first(where: { $0.conforms(to: .plainText) }) {
            (string, via) = try await loadText(provider, type: text)
        } else if types.contains(.url) {
            (string, via) = (try await load(URL.self, from: provider).absoluteString, "URL")
        } else {
            return "skipped (no text, URL or image)"
        }
        try Data(string.utf8).write(to: folder.appending(path: "\(name).txt"), options: .atomic)
        return "\(name).txt (\(string.count) characters, via \(via))"
    }

    /// Apps register text as different classes (a string, data, an attributed string), and asking for the wrong one
    /// fails ("could not coerce an item to class NSString"), so each is tried in turn. Logs which one worked.
    private static func loadText(_ provider: NSItemProvider, type: UTType) async throws -> (String, String) {
        if let string = try? await load(String.self, from: provider) {
            return (string, "String")
        }
        if let data = try? await loadData(provider, type: type), let string = String(data: data, encoding: .utf8) {
            return (string, "data")
        }
        let string: String = try await loadObject(NSAttributedString.self, from: provider) { $0.string }
        return (string, "NSAttributedString")
    }

    /// Copies the file the app hands over, never decoding it (an extension's memory limit is tight). When an app offers
    /// no file (an in-memory image), its data representation is written instead. Either way the file is then named after
    /// the format in its bytes: apps that offer only `public.image` (Telegram) give no extension.
    private static func saveImage(_ provider: NSItemProvider, type: UTType, to folder: URL, name: String) async throws
        -> String
    {
        var file: URL
        var via: String
        do {
            file = try await copyFile(provider, type: type, to: folder, name: name)
            via = "file"
        } catch {
            let data = try await loadData(provider, type: type)
            file = folder.appending(path: "\(name).\(type.preferredFilenameExtension ?? "img")")
            try data.write(to: file, options: .atomic)
            via = "data; no file: \(error.localizedDescription)"
        }
        if let named = namedAfterItsFormat(file) {
            file = named
        } else {
            // ImageIO can't read the bytes (an app shared an image object, not an image file): decode it once and keep
            // a PNG. The first bytes go to the log, to learn what the app sent.
            let head = (try? FileHandle(forReadingFrom: file).read(upToCount: 8))?.map { String(format: "%02x", $0) }
            try? FileManager.default.removeItem(at: file)
            let png: Data = try await loadObject(UIImage.self, from: provider) { $0.pngData() }
            file = folder.appending(path: "\(name).png")
            try png.write(to: file, options: .atomic)
            via += "; unreadable (\(head?.joined() ?? "?")), re-encoded as PNG"
        }
        let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return "\(file.lastPathComponent) (\(via), \(size.formatted(.byteCount(style: .file))))"
    }

    /// Renames the file to the extension of the format ImageIO finds in its bytes; nil when ImageIO can't read it.
    private static func namedAfterItsFormat(_ url: URL) -> URL? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let format = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }),
            let ext = format.preferredFilenameExtension
        else { return nil }
        let named = url.deletingPathExtension().appendingPathExtension(ext)
        guard named != url else { return url }
        return (try? FileManager.default.moveItem(at: url, to: named)) != nil ? named : url
    }

    private static func loadData(_ provider: NSItemProvider, type: UTType) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadDataRepresentation(for: type) { data, error in
                if let data {
                    continuation.resume(returning: data)
                } else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                }
            }
        }
    }

    /// `loadObject(ofClass:)` for a class that isn't Sendable: `transform` turns it into a value inside the handler.
    private static func loadObject<Object: NSItemProviderReading & SendableMetatype, Value: Sendable>(
        _: Object.Type, from provider: NSItemProvider, transform: @escaping @Sendable (Object) -> Value?
    ) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            _ = provider.loadObject(ofClass: Object.self) { object, error in
                if let value = (object as? Object).flatMap(transform) {
                    continuation.resume(returning: value)
                } else {
                    continuation.resume(throwing: error ?? CocoaError(.fileReadUnknown))
                }
            }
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
