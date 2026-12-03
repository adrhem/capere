import CapereKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// Phase 1 spike (plan D2): lists what the extensions saved in `Spike/`, with their log, and copies an item back to the
/// clipboard (tap: the original bytes; menu: the original plus a JPEG), to see which apps accept which. Throwaway:
/// Phase 3's screen replaces it.
struct SpikeView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var files: [URL] = []
    @State private var log = ""
    private let folder = AppGroup.containerURL()?.appending(path: "Spike", directoryHint: .isDirectory)

    var body: some View {
        List {
            if !files.isEmpty {
                Section("Items") {
                    ForEach(files, id: \.self) { url in
                        Button {
                            copy(url, addingJPEG: false)
                        } label: {
                            SpikeRow(url: url)
                        }
                        .tint(.primary)
                        .contextMenu {
                            Button("Copy Original", systemImage: "doc.on.doc") { copy(url, addingJPEG: false) }
                            if isImage(url) {
                                Button("Copy Original + JPEG", systemImage: "photo") { copy(url, addingJPEG: true) }
                            }
                        }
                    }
                }
            }
            if !log.isEmpty {
                Section("Log") {
                    Text(log)
                        .font(.caption.monospaced())
                        .textSelection(.enabled)
                }
            }
        }
        .overlay {
            if files.isEmpty && log.isEmpty {
                ContentUnavailableView(
                    "No Items",
                    systemImage: "doc.on.clipboard",
                    description: Text("Share text or an image and choose Save to Capere.")
                )
            }
        }
        .navigationTitle("Spike")
        .toolbar {
            Button("Clear", systemImage: "trash", role: .destructive) { clear() }
        }
        .refreshable { reload() }
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active { reload() }
        }
    }

    private func reload() {
        guard let folder else { return }
        let contents = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        // Names start with a millisecond timestamp, so the newest sort last.
        files = contents.filter { $0.lastPathComponent != "log.txt" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
        log = (try? String(contentsOf: folder.appending(path: "log.txt"), encoding: .utf8)) ?? ""
    }

    private func clear() {
        guard let folder else { return }
        try? FileManager.default.removeItem(at: folder)
        reload()
    }

    private func isImage(_ url: URL) -> Bool {
        UTType(filenameExtension: url.pathExtension)?.conforms(to: .image) ?? false
    }

    private func copy(_ url: URL, addingJPEG: Bool) {
        guard let data = try? Data(contentsOf: url) else { return }
        guard let type = UTType(filenameExtension: url.pathExtension), type.conforms(to: .image) else {
            UIPasteboard.general.string = String(decoding: data, as: UTF8.self)
            return
        }
        var item: [String: Any] = [type.identifier: data]
        if addingJPEG, type != .jpeg, let jpeg = UIImage(data: data)?.jpegData(compressionQuality: 0.9) {
            item[UTType.jpeg.identifier] = jpeg
        }
        UIPasteboard.general.setItems([item])
    }
}

private struct SpikeRow: View {
    let url: URL

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let image = thumbnail() {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 160)
            } else {
                Text((try? String(contentsOf: url, encoding: .utf8)) ?? "")
                    .lineLimit(4)
            }
            Text("\(url.lastPathComponent) · \(size())")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func size() -> String {
        let bytes = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        return bytes.formatted(.byteCount(style: .file))
    }

    /// ponytail: decoded on the main thread while the row renders; fine for a spike's few items. Phase 3 decodes
    /// off the main thread, only while the card is on screen (plan D3).
    private func thumbnail() -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 480,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}
