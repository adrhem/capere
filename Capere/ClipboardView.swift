import CapereKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// The one screen (plan D6, D7): the saved items as cards, newest first, pinned on top. Tap a card to copy it.
struct ClipboardView: View {
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(Retention.key, store: AppGroup.defaults) private var retention = Retention.default
    @State private var items: [Item] = []
    @State private var copies = 0
    @State private var showsCopied = false
    @State private var confirmsClear = false
    @State private var showsSettings = false
    @State private var query = ""
    private let store = Store.shared()

    var body: some View {
        NavigationStack {
            // Every minute: expired items leave the list while it's open, and relative dates stay current (plan D5).
            TimelineView(.everyMinute) { timeline in
                // ponytail: search reads every text file on each keystroke; fine for a few hundred items up to 1 MB
                // each. Upgrade path: cache the texts with the list.
                let visible = items.filter { !retention.hasExpired($0, now: timeline.date) && $0.matches(query) }
                List(visible) { item in
                    ItemCard(item: item, now: timeline.date) {
                        copy(item)
                    } setPinned: { pin in
                        change { try $0.setPinned(item, pin, now: .now) }
                    } delete: {
                        change { try $0.delete(item) }
                    }
                }
                .overlay {
                    if visible.isEmpty && !query.isEmpty {
                        ContentUnavailableView.search(text: query)
                    } else if visible.isEmpty {
                        ContentUnavailableView(
                            "No Items", systemImage: "doc.on.clipboard",
                            description: Text("Share text or an image to Capere, or paste it here."))
                    }
                }
            }
            .navigationTitle("Capere")
            // Text only (plan D7): a search button that opens the field.
            .searchable(text: $query, prompt: "Search Text")
            .searchToolbarBehavior(.minimize)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Settings", systemImage: "gear") { showsSettings = true }
                }
                // At the title's height, not at the bottom as iOS places it by default.
                DefaultToolbarItem(kind: .search, placement: .topBarTrailing)
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button("Clear", systemImage: "trash") { confirmsClear = true }
                        .disabled(!items.contains { !$0.isPinned })
                        // On the button, so the popover points at it, not at the list.
                        .confirmationDialog(
                            "Clear the clipboard?", isPresented: $confirmsClear, titleVisibility: .visible
                        ) {
                            Button("Clear", role: .destructive) { change { $0.clear() } }
                        } message: {
                            Text("Pinned items stay.")
                        }
                    PasteButton(supportedContentTypes: [.plainText, .image, .url], payloadAction: paste)
                        .labelStyle(.iconOnly)
                }
            }
            .sheet(isPresented: $showsSettings) { SettingsView() }
        }
        .overlay(alignment: .bottom) {
            if showsCopied {
                Label("Copied", systemImage: "checkmark")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 20)
                    .padding(.vertical, 12)
                    .glassEffect()
                    .padding(.bottom, 32)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.default, value: showsCopied)
        .sensoryFeedback(.success, trigger: copies)
        .task(id: copies) {
            guard copies > 0 else { return }
            showsCopied = true
            AccessibilityNotification.Announcement("Copied").post()
            try? await Task.sleep(for: .seconds(1.5))
            showsCopied = false
        }
        // The extension saves while Capere is in the background: read the folders again on coming back (plan D3).
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active { reload() }
        }
        .onChange(of: retention) { reload() }
    }

    private func reload() {
        guard let store else { return }
        store.prune(now: .now, retention: retention)
        withAnimation { items = store.items(now: .now, retention: retention) }
    }

    private func change(_ action: (Store) throws -> Void) {
        guard let store else { return }
        try? action(store)
        reload()
    }

    private func paste(_ providers: [NSItemProvider]) {
        guard let store else { return }
        Task {
            let now = Date.now
            for (index, provider) in providers.enumerated() {
                // One millisecond apart, so several items keep their order, the first on top.
                _ = try? await store.save(provider, now: now.addingTimeInterval(-Double(index) / 1000))
            }
            reload()
        }
    }

    /// Text as a string; an image with its original bytes and type (plan D6).
    private func copy(_ item: Item) {
        if let text = item.text() {
            UIPasteboard.general.string = text
        } else if let data = try? Data(contentsOf: item.url) {
            UIPasteboard.general.setItems([[item.type.identifier: data]])
        } else {
            return
        }
        copies += 1
    }
}

private struct ItemCard: View {
    let item: Item
    let now: Date
    let copy: () -> Void
    let setPinned: (Bool) -> Void
    let delete: () -> Void
    private let text: String?

    init(
        item: Item, now: Date, copy: @escaping () -> Void, setPinned: @escaping (Bool) -> Void,
        delete: @escaping () -> Void
    ) {
        self.item = item
        self.now = now
        self.copy = copy
        self.setPinned = setPinned
        self.delete = delete
        text = item.text()
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: copy) {
                VStack(alignment: .leading, spacing: 8) {
                    if let text {
                        Text(text).lineLimit(6)
                    } else {
                        Thumbnail(url: item.url)
                    }
                    HStack(spacing: 4) {
                        if item.isPinned {
                            Image(systemName: "pin.fill").foregroundStyle(.tint)
                        }
                        Text(item.date, format: .relative(presentation: .named, unitsStyle: .abbreviated))
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(
                text.map { String(localized: "Copy: \(String($0.prefix(200)))") } ?? String(localized: "Copy: Image")
            )
            .accessibilityValue(item.isPinned ? String(localized: "Pinned") : "")
            .accessibilityAddTraits(.isButton)
            .accessibilityActions {
                pinButton
                Button("Delete", action: delete)
            }

            share
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
        .contextMenu {
            Button("Copy", systemImage: "doc.on.doc", action: copy)
            share
            pinButton
            Button("Delete", systemImage: "trash", role: .destructive, action: delete)
        }
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive, action: delete)
        }
    }

    private var pinButton: some View {
        Button(item.isPinned ? "Unpin" : "Pin", systemImage: item.isPinned ? "pin.slash" : "pin") {
            setPinned(!item.isPinned)
        }
    }

    @ViewBuilder private var share: some View {
        if let text {
            ShareLink(item: text)
        } else {
            ShareLink(item: item.url)
        }
    }
}

/// An image card's picture, decoded at the card's size, off the main thread and only while the card is on screen (D3).
private struct Thumbnail: View {
    let url: URL
    @State private var image: UIImage?

    var body: some View {
        Group {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
            } else {
                Rectangle().fill(.quaternary).aspectRatio(4 / 3, contentMode: .fit)
            }
        }
        .frame(maxHeight: 320, alignment: .leading)
        .clipShape(.rect(cornerRadius: 12))
        .accessibilityHidden(true)
        .task(id: url) { image = await Self.downsample(url) }
    }

    @concurrent private static func downsample(_ url: URL) async -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1200,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map { UIImage(cgImage: $0) }
    }
}
