import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// A saved text or image: one file in `Items/` or `Pinned/`, named by the SHA-256 of its bytes (plan D3).
public struct Item: Identifiable, Hashable, Sendable {
    public let url: URL
    /// When it was saved, or last saved again: the file's modification date.
    public let date: Date
    public let isPinned: Bool

    /// The file name, which pinning keeps: the hash and the extension.
    public var id: String { url.lastPathComponent }
    public var isText: Bool { url.pathExtension == "txt" }
    public var type: UTType { UTType(filenameExtension: url.pathExtension) ?? .data }

    public func text() -> String? { isText ? try? String(contentsOf: url, encoding: .utf8) : nil }
}

/// The clipboard history on disk (plan D3): `Items/<sha256>.<ext>` and `Pinned/<sha256>.<ext>` under `root`, ordered by
/// modification date. No database and no state in memory, so the app and the extension can both use it: every call
/// reads the folders again. The clock is passed in (`now`), never read here.
public struct Store: Sendable {
    public enum Failure: Error, Equatable {
        /// Only whitespace.
        case emptyText
        /// ImageIO can't read the bytes: the caller can decode the image itself and save it as data.
        case unreadableImage
    }

    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    /// The store in the App Group container; nil when the bundle has no group (tests, previews).
    public static func shared() -> Store? {
        AppGroup.containerURL().map(Store.init)
    }

    var unpinned: URL { root.appending(path: "Items", directoryHint: .isDirectory) }
    var pinned: URL { root.appending(path: "Pinned", directoryHint: .isDirectory) }

    // MARK: Saving

    @discardableResult
    public func save(text: String, now: Date) throws -> Item {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw Failure.emptyText }
        let temporary = try temporaryFile()
        try Data(text.utf8).write(to: temporary)
        return try add(temporary, extension: "txt", now: now)
    }

    /// Copies the image file, never decoding it (an extension's memory limit is tight), and names it after the format in
    /// its bytes: some apps offer only `public.image`, with no extension.
    @discardableResult
    public func save(imageAt source: URL, now: Date) throws -> Item {
        let temporary = try temporaryFile()
        try FileManager.default.copyItem(at: source, to: temporary)
        return try addImage(temporary, now: now)
    }

    @discardableResult
    public func save(imageData data: Data, now: Date) throws -> Item {
        let temporary = try temporaryFile()
        try data.write(to: temporary)
        return try addImage(temporary, now: now)
    }

    private func addImage(_ temporary: URL, now: Date) throws -> Item {
        guard let source = CGImageSourceCreateWithURL(temporary as CFURL, nil),
            let format = CGImageSourceGetType(source).flatMap({ UTType($0 as String) }),
            let ext = format.preferredFilenameExtension
        else {
            try? FileManager.default.removeItem(at: temporary)
            throw Failure.unreadableImage
        }
        return try add(temporary, extension: ext, now: now)
    }

    /// Hidden (a leading dot), so listing skips it until it's moved to its final name: a save is atomic.
    private func temporaryFile() throws -> URL {
        try createFolder(unpinned)
        return unpinned.appending(path: ".\(UUID().uuidString).tmp")
    }

    /// Moves the file to its hash's name. The same bytes saved again only move to the top (a new date), pinned or not.
    private func add(_ temporary: URL, extension ext: String, now: Date) throws -> Item {
        let fileManager = FileManager.default
        let data = try Data(contentsOf: temporary, options: .mappedIfSafe)
        let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        let name = "\(hash).\(ext)"
        let existing = [pinned, unpinned].map { $0.appending(path: name) }.first {
            fileManager.fileExists(atPath: $0.path)
        }
        let destination = existing ?? unpinned.appending(path: name)
        if existing == nil {
            do {
                try fileManager.moveItem(at: temporary, to: destination)
            } catch  where fileManager.fileExists(atPath: destination.path) {
                // The other process saved the same bytes in the meantime.
            }
        }
        try? fileManager.removeItem(at: temporary)
        try touch(destination, now: now)
        return Item(url: destination, date: now, isPinned: destination.deletingLastPathComponent() == pinned)
    }

    // MARK: Reading

    /// Pinned items first, then the rest; newest first in each group. Unpinned items older than `retention` are left out,
    /// even before `prune` deletes them (plan D5).
    public func items(now: Date, retention: Retention) -> [Item] {
        let newestFirst: (Item, Item) -> Bool = { $0.date > $1.date }
        let unpinned = list(unpinned, pinned: false).filter { !retention.hasExpired($0, now: now) }
        return list(pinned, pinned: true).sorted(by: newestFirst) + unpinned.sorted(by: newestFirst)
    }

    private func list(_ folder: URL, pinned: Bool) -> [Item] {
        let urls =
            (try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles))
            ?? []
        return urls.compactMap { url in
            let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            // Built from `folder`: the listing resolves symlinks (/var → /private/var), so its URLs differ from saved ones.
            return date.map { Item(url: folder.appending(path: url.lastPathComponent), date: $0, isPinned: pinned) }
        }
    }

    // MARK: Changing

    /// Unpinning counts as saving again (a new date), so an item pinned long ago isn't deleted the moment it's unpinned.
    @discardableResult
    public func setPinned(_ item: Item, _ pin: Bool, now: Date) throws -> Item {
        guard item.isPinned != pin else { return item }
        let folder = pin ? pinned : unpinned
        try createFolder(folder)
        let destination = folder.appending(path: item.id)
        try FileManager.default.moveItem(at: item.url, to: destination)
        let date = pin ? item.date : now
        if !pin { try touch(destination, now: now) }
        return Item(url: destination, date: date, isPinned: pin)
    }

    public func delete(_ item: Item) throws {
        try FileManager.default.removeItem(at: item.url)
    }

    /// Deletes every unpinned item (plan D6).
    public func clear() throws {
        for item in list(unpinned, pinned: false) { try delete(item) }
    }

    /// Deletes the unpinned items older than `retention` (plan D5).
    public func prune(now: Date, retention: Retention) throws {
        for item in list(unpinned, pinned: false) where retention.hasExpired(item, now: now) { try delete(item) }
    }

    // MARK: Files

    private func touch(_ url: URL, now: Date) throws {
        var attributes: [FileAttributeKey: Any] = [.modificationDate: now]
        #if os(iOS)
            // A clipboard may hold passwords; the app and the extension only run unlocked (plan D3).
            attributes[.protectionKey] = FileProtectionType.complete
        #endif
        try FileManager.default.setAttributes(attributes, ofItemAtPath: url.path)
    }

    /// Short-lived data: kept out of iCloud backups (plan D3).
    private func createFolder(_ folder: URL) throws {
        guard !FileManager.default.fileExists(atPath: folder.path) else { return }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = folder
        try folder.setResourceValues(values)
    }
}
