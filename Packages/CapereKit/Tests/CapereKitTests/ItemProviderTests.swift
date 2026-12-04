#if canImport(UIKit)
    import Foundation
    import Testing
    import UIKit
    import UniformTypeIdentifiers

    @testable import CapereKit

    /// The shapes apps hand over through the share sheet or the clipboard. Runs on the simulator (`make test-sim`).
    final class ItemProviderTests {
        let store = Store(root: FileManager.default.temporaryDirectory.appending(path: "CapereKitTests-\(UUID())"))
        let now = Date(timeIntervalSince1970: 1_800_000_000)

        deinit {
            try? FileManager.default.removeItem(at: store.root)
        }

        /// How apps register text: as a string, as plain-text data, as an attributed string, or as plain-text data that
        /// holds a keyed archive of a string (Messages).
        enum TextShape: CaseIterable, Sendable {
            case string, data, attributedString, archived

            func provider() -> NSItemProvider {
                switch self {
                case .string:
                    return NSItemProvider(object: "hello" as NSString)
                case .data:
                    let provider = NSItemProvider()
                    provider.registerDataRepresentation(for: .plainText) {
                        $0(Data("hello".utf8), nil)
                        return nil
                    }
                    return provider
                case .attributedString:
                    return NSItemProvider(object: NSAttributedString(string: "hello"))
                case .archived:
                    let provider = NSItemProvider()
                    provider.registerDataRepresentation(for: .plainText) {
                        $0(
                            try? NSKeyedArchiver.archivedData(
                                withRootObject: "hello" as NSString, requiringSecureCoding: true), nil)
                        return nil
                    }
                    return provider
                }
            }
        }

        @Test(arguments: TextShape.allCases)
        func savesTextInAnyClass(_ shape: TextShape) async throws {
            let item = try #require(try await store.save(shape.provider(), now: now))
            #expect(item.text() == "hello")
        }

        @Test func savesAWebURLAsText() async throws {
            let provider = NSItemProvider(object: URL(string: "https://example.com/a")! as NSURL)
            let item = try #require(try await store.save(provider, now: now))
            #expect(item.text() == "https://example.com/a")
        }

        @Test func savesImageDataOfferedOnlyAsPublicImage() async throws {
            let png = try StoreTests.png()
            let provider = NSItemProvider()
            provider.registerDataRepresentation(for: .image) {
                $0(png, nil)
                return nil
            }
            let item = try #require(try await store.save(provider, now: now))
            #expect(item.type == .png)
        }

        @Test func savesAnImageObject() async throws {
            let image = try #require(UIImage(data: try StoreTests.png()))
            let item = try #require(try await store.save(NSItemProvider(object: image), now: now))
            #expect(!item.isText)
            #expect(UIImage(contentsOfFile: item.url.path) != nil)
        }

        /// Older apps (Telegram) register an image the pre-iOS 11 way, only as `public.image`: a file URL, data or an image
        /// object, which the newer loading calls can't coerce.
        enum LegacyImageShape: CaseIterable, Sendable {
            case fileURL, data, image

            func provider(png: Data, folder: URL) throws -> NSItemProvider {
                let item: any NSSecureCoding
                switch self {
                case .fileURL:
                    let url = folder.appending(path: "legacy-image")
                    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    try png.write(to: url)
                    item = url as NSURL
                case .data:
                    item = png as NSData
                case .image:
                    item = try #require(UIImage(data: png))
                }
                return NSItemProvider(item: item, typeIdentifier: UTType.image.identifier)
            }
        }

        @Test(arguments: LegacyImageShape.allCases)
        func savesAnImageRegisteredTheOldWay(_ shape: LegacyImageShape) async throws {
            let provider = try shape.provider(png: StoreTests.png(), folder: store.root.appending(path: "source"))
            let item = try #require(try await store.save(provider, now: now))
            #expect(UIImage(contentsOfFile: item.url.path) != nil)
        }

        @Test func skipsAnythingElse() async throws {
            let provider = NSItemProvider()
            provider.registerDataRepresentation(for: .pdf) {
                $0(Data([1, 2, 3]), nil)
                return nil
            }
            #expect(try await store.save(provider, now: now) == nil)
        }
    }
#endif
