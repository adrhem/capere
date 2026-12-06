import CoreGraphics
import CoreText
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import CapereKit

/// Each test gets its own temporary folder, never the App Group container.
final class StoreTests {
    let store = Store(root: FileManager.default.temporaryDirectory.appending(path: "CapereKitTests-\(UUID())"))
    let start = Date(timeIntervalSince1970: 1_800_000_000)

    deinit {
        try? FileManager.default.removeItem(at: store.root)
    }

    func minutes(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }

    @Test func savesTextNamedByItsHash() throws {
        let item = try store.save(text: "hello", now: start)
        // SHA-256 of "hello"
        #expect(item.id == "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824.txt")
        #expect(item.text() == "hello")
        #expect(store.items(now: start, retention: .never) == [item])
    }

    @Test func refusesEmptyText() {
        #expect(throws: Store.Failure.emptyText) { try store.save(text: " \n", now: start) }
        #expect(store.items(now: start, retention: .never).isEmpty)
    }

    @Test func listsNewestFirst() throws {
        let old = try store.save(text: "old", now: start)
        let new = try store.save(text: "new", now: minutes(1))
        #expect(store.items(now: minutes(2), retention: .never).map(\.id) == [new.id, old.id])
    }

    @Test func savingTheSameContentAgainMovesItToTheTop() throws {
        try store.save(text: "a", now: start)
        try store.save(text: "b", now: minutes(1))
        let again = try store.save(text: "a", now: minutes(2))
        let items = store.items(now: minutes(3), retention: .never)
        #expect(items.count == 2)
        #expect(items.first == again)
        #expect(items.first?.date == minutes(2))
    }

    @Test func pinnedItemsComeFirstAndSurviveClearAndPrune() throws {
        let pinned = try store.setPinned(try store.save(text: "keep", now: start), true, now: start)
        try store.save(text: "newer", now: minutes(1))
        #expect(store.items(now: minutes(1), retention: .never).map { $0.text() } == ["keep", "newer"])

        store.prune(now: minutes(60 * 48), retention: .oneDay)
        #expect(store.items(now: minutes(60 * 48), retention: .never) == [pinned])

        try store.save(text: "another", now: minutes(2))
        store.clear()
        #expect(store.items(now: minutes(3), retention: .never) == [pinned])
    }

    @Test func savingPinnedContentAgainKeepsItPinned() throws {
        try store.setPinned(try store.save(text: "a", now: start), true, now: start)
        let again = try store.save(text: "a", now: minutes(1))
        #expect(again.isPinned)
        #expect(store.items(now: minutes(1), retention: .never) == [again])
    }

    @Test func unpinningCountsAsSavingAgain() throws {
        let pinned = try store.setPinned(try store.save(text: "a", now: start), true, now: start)
        let unpinned = try store.setPinned(pinned, false, now: minutes(60 * 48))
        #expect(!unpinned.isPinned)
        #expect(store.items(now: minutes(60 * 48 + 1), retention: .oneDay) == [unpinned])
    }

    @Test func expiredItemsAreHiddenThenPruned() throws {
        let old = try store.save(text: "old", now: start)
        let recent = try store.save(text: "recent", now: minutes(2))
        let now = minutes(16)
        #expect(store.items(now: now, retention: .fifteenMinutes) == [recent])
        #expect(FileManager.default.fileExists(atPath: old.url.path))

        store.prune(now: now, retention: .fifteenMinutes)
        #expect(!FileManager.default.fileExists(atPath: old.url.path))
        #expect(store.items(now: now, retention: .never) == [recent])
    }

    @Test func neverKeepsEverything() throws {
        try store.save(text: "a", now: start)
        store.prune(now: minutes(60 * 24 * 365), retention: .never)
        #expect(store.items(now: minutes(60 * 24 * 365), retention: .never).count == 1)
    }

    @Test func deletesOneItem() throws {
        let a = try store.save(text: "a", now: start)
        let b = try store.save(text: "b", now: minutes(1))
        try store.delete(a)
        #expect(store.items(now: minutes(1), retention: .never) == [b])
    }

    @Test func imagesAreNamedAfterTheFormatInTheirBytes() throws {
        // Saved with no extension, as an app that offers only `public.image` hands it over.
        let source = store.root.appending(path: "shared-image")
        try FileManager.default.createDirectory(at: store.root, withIntermediateDirectories: true)
        try Self.png().write(to: source)

        let fromFile = try store.save(imageAt: source, now: start)
        #expect(fromFile.url.pathExtension == "png")
        #expect(fromFile.type == .png)
        #expect(!fromFile.isText)

        // The same bytes as data are the same item.
        let fromData = try store.save(imageData: Self.png(), now: minutes(1))
        #expect(fromData.id == fromFile.id)
        #expect(store.items(now: minutes(1), retention: .never).count == 1)
    }

    @Test func recognizesTheLinesOfTextInAnImage() async throws {
        let image = try store.save(imageData: Self.png(lines: ["Hello Capere", "Second line"]), now: start)
        let lines: [String]
        do {
            lines = try await image.recognizedLines()
        } catch {
            // CI's macOS VMs can't run text recognition: Vision throws `unknownError` there. Real Macs and iPhones can.
            try Test.cancel("Vision can't recognize text on this machine: \(error)")
        }
        #expect(lines == ["Hello Capere", "Second line"])
        #expect(try await store.save(imageData: Self.png(), now: start).recognizedLines() == [])
        #expect(try await store.save(text: "Hello", now: start).recognizedLines() == [])
    }

    @Test func refusesBytesThatAreNotAnImage() {
        #expect(throws: Store.Failure.unreadableImage) { try store.save(imageData: Data("text".utf8), now: start) }
        #expect(store.items(now: start, retention: .never).isEmpty)
        // No temporary file is left behind either.
        #expect((try? FileManager.default.contentsOfDirectory(atPath: store.unpinned.path)) == [])
    }

    @Test func refusesTextOverTheLimit() {
        let text = String(repeating: "a", count: Store.maxTextBytes + 1)
        #expect(throws: Store.Failure.tooLarge) { try store.save(text: text, now: start) }
        #expect(store.items(now: start, retention: .never).isEmpty)
    }

    @Test func pruneRemovesAbandonedTemporaryFiles() throws {
        try store.save(text: "a", now: start)
        // As an extension killed mid-save leaves it: hidden, so the list never shows it.
        let abandoned = store.unpinned.appending(path: ".abandoned.tmp")
        let fresh = store.unpinned.appending(path: ".fresh.tmp")
        try Data("secret".utf8).write(to: abandoned)
        try Data("saving".utf8).write(to: fresh)
        try FileManager.default.setAttributes([.modificationDate: start], ofItemAtPath: abandoned.path)
        try FileManager.default.setAttributes([.modificationDate: minutes(55)], ofItemAtPath: fresh.path)

        store.prune(now: minutes(60), retention: .never)
        #expect(!FileManager.default.fileExists(atPath: abandoned.path))
        #expect(FileManager.default.fileExists(atPath: fresh.path))
    }

    @Test func contentInBothFoldersShowsOncePinned() throws {
        // An extension saved "a" while the app pinned it: one copy in each folder.
        let unpinned = try store.save(text: "a", now: start)
        try FileManager.default.createDirectory(at: store.pinned, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: unpinned.url, to: store.pinned.appending(path: unpinned.id))

        let items = store.items(now: minutes(1), retention: .never)
        #expect(items.map(\.id) == [unpinned.id])
        #expect(items.first?.isPinned == true)

        // Pinning the stray copy keeps one.
        try store.setPinned(unpinned, true, now: minutes(1))
        #expect(!FileManager.default.fileExists(atPath: unpinned.url.path))
        #expect(store.items(now: minutes(1), retention: .never).count == 1)
    }

    @Test func searchFindsEveryWordInAnyOrderIgnoringCaseAndAccents() throws {
        let item = try store.save(text: "La primera ley de la robótica por Isaac Asimov.", now: start)
        #expect(item.matches("robotica asimov"))
        #expect(item.matches("ASIMOV  Robótica"))
        #expect(item.matches("isaac"))
        #expect(!item.matches("robotica tolkien"))
        #expect(item.matches(" "))

        let image = try store.save(imageData: Self.png(), now: start)
        #expect(!image.matches("png"))
        #expect(image.matches(""))
    }

    @Test func retentionReadsItsSavedValue() throws {
        let defaults = try #require(UserDefaults(suiteName: "CapereKitTests-\(UUID())"))
        #expect(Retention(from: defaults) == .never)
        defaults.set(Retention.oneHour.rawValue, forKey: Retention.key)
        #expect(Retention(from: defaults) == .oneHour)
    }

    /// A PNG made here, so no image is committed: 2×2 and red, or the given lines in black on white.
    static func png(lines: [String] = []) throws -> Data {
        let (width, height) = lines.isEmpty ? (2, 2) : (800, 100 * lines.count)
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(red: 1, green: lines.isEmpty ? 0 : 1, blue: lines.isEmpty ? 0 : 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(red: 0, green: 0, blue: 0, alpha: 1)
        let font = CTFontCreateWithName("Helvetica" as CFString, 48, nil)
        for (index, line) in lines.enumerated() {
            let text = NSAttributedString(
                string: line,
                attributes: [
                    NSAttributedString.Key(kCTFontAttributeName as String): font,
                    NSAttributedString.Key(kCTForegroundColorFromContextAttributeName as String): true,
                ])
            // Core Graphics counts from the bottom: the first line goes on top.
            context.textPosition = CGPoint(x: 20, y: height - 100 * (index + 1) + 35)
            CTLineDraw(CTLineCreateWithAttributedString(text), context)
        }
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }
}
