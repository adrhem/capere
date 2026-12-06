#if canImport(UIKit)
    import Foundation
    import UIKit
    import UniformTypeIdentifiers

    // iOS only: UIKit decodes the images ImageIO can't read, and makes attributed strings readable from a provider.
    // Tested on the simulator (`make test-sim`).
    extension Store {
        /// `ponytail:` 16 MP decode to 64 MB, about half an extension's memory, leaving room for the PNG. Only images ImageIO
        /// can't read are decoded; a camera photo comes as a file and is never decoded. Upgrade path: downsample instead.
        static let maxDecodedPixels: CGFloat = 16_000_000

        /// Saves what an item provider holds, from the share sheet or the paste control (plan D2, D6): an image, text, or a web
        /// URL as text. Nil when it holds none of them.
        nonisolated(nonsending) public func save(_ provider: NSItemProvider, now: Date) async throws -> Item? {
            let types = provider.registeredTypeIdentifiers.compactMap { UTType($0) }
            if let image = types.first(where: { $0.conforms(to: .image) }) {
                return try await saveImage(from: provider, type: image, now: now)
            }
            if let text = types.first(where: { $0.conforms(to: .plainText) }) {
                return try save(text: try await provider.text(type: text), now: now)
            }
            if types.contains(.url) {
                return try save(text: try await provider.bridged(URL.self).absoluteString, now: now)
            }
            return nil
        }

        /// The file the app hands over is copied, never decoded (an extension's memory limit is tight). With no file, its
        /// data is saved instead. Only an image object (no file or data ImageIO can read) is decoded, once, to PNG.
        nonisolated(nonsending) private func saveImage(from provider: NSItemProvider, type: UTType, now: Date)
            async throws -> Item
        {
            do {
                return try await withCheckedThrowingContinuation { continuation in
                    // The file only exists inside the handler, so it's saved there.
                    _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, error in
                        continuation.resume(
                            with: Result {
                                guard let url else { throw error ?? CocoaError(.fileReadUnknown) }
                                return try save(imageAt: url, now: now)
                            })
                    }
                }
            } catch Failure.unreadableImage {
            } catch {
                if let data = try? await provider.data(type: type), let item = try? save(imageData: data, now: now) {
                    return item
                }
            }
            let png: @Sendable (UIImage) -> Result<Data, Failure>? = { image in
                let pixels = image.size.width * image.scale * image.size.height * image.scale
                guard pixels <= Self.maxDecodedPixels else { return .failure(.tooLarge) }
                return image.pngData().map { .success($0) }
            }
            // An image object registered today, then one registered the old way.
            if let data = try? await provider.object(UIImage.self, transform: png) {
                return try save(imageData: data.get(), now: now)
            }
            return try await save(imageData: provider.image(type: type, transform: png).get(), now: now)
        }
    }

    extension NSItemProvider {
        /// Apps register text as different classes (a string, data, an attributed string), and asking for the wrong one
        /// fails ("could not coerce an item to class NSString"), so each is tried in turn. Messages hands over plain-text
        /// data that is a keyed archive of a string: it's unarchived, never saved as is.
        nonisolated(nonsending) func text(type: UTType) async throws -> String {
            if let string = try? await bridged(String.self) { return string }
            if let data = try? await data(type: type) {
                let archived = try? NSKeyedUnarchiver.unarchivedObject(
                    ofClasses: [NSString.self, NSAttributedString.self], from: data)
                if let string = (archived as? String) ?? (archived as? NSAttributedString)?.string
                    ?? String(data: data, encoding: .utf8)
                {
                    return string
                }
            }
            return try await object(NSAttributedString.self) { $0.string }
        }

        nonisolated(nonsending) func data(type: UTType) async throws -> Data {
            try await withCheckedThrowingContinuation { continuation in
                _ = loadDataRepresentation(for: type) { data, error in
                    continuation.resume(with: Result { try data ?? { throw error ?? CocoaError(.fileReadUnknown) }() })
                }
            }
        }

        /// The image object an app registered, decoded by `transform` inside the handler. `loadItem` hands it over as the
        /// app registered it, so it also reads one registered the pre-iOS 11 way, `NSItemProvider(item:typeIdentifier:)`
        /// under `public.image` (Telegram), which `loadObject(ofClass:)` can't coerce to `UIImage`. Deprecated in iOS 27,
        /// with no replacement that reads it.
        @diagnose(DeprecatedDeclaration, as: ignored)
        nonisolated(nonsending) func image<Value: Sendable>(
            type: UTType, transform: @escaping @Sendable (UIImage) -> Value?
        ) async throws -> Value {
            try await withCheckedThrowingContinuation { continuation in
                loadItem(forTypeIdentifier: type.identifier) { item, error in
                    let value = (item as? UIImage).flatMap(transform)
                    continuation.resume(with: Result { try value ?? { throw error ?? CocoaError(.fileReadUnknown) }() })
                }
            }
        }

        /// `loadObject(ofClass:)` for the Swift types bridged to an `NSItemProviderReading` class (String, URL).
        nonisolated(nonsending) func bridged<T: _ObjectiveCBridgeable & Sendable>(_: T.Type) async throws -> T
        where T._ObjectiveCType: NSItemProviderReading {
            try await withCheckedThrowingContinuation { continuation in
                _ = loadObject(ofClass: T.self) { value, error in
                    continuation.resume(with: Result { try value ?? { throw error ?? CocoaError(.fileReadUnknown) }() })
                }
            }
        }

        /// `loadObject(ofClass:)` for a class that isn't Sendable: `transform` turns it into a value inside the handler.
        nonisolated(nonsending) func object<Object: NSItemProviderReading & SendableMetatype, Value: Sendable>(
            _: Object.Type, transform: @escaping @Sendable (Object) -> Value?
        ) async throws -> Value {
            try await withCheckedThrowingContinuation { continuation in
                _ = loadObject(ofClass: Object.self) { object, error in
                    let value = (object as? Object).flatMap(transform)
                    continuation.resume(with: Result { try value ?? { throw error ?? CocoaError(.fileReadUnknown) }() })
                }
            }
        }
    }
#endif
