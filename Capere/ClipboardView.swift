import CapereKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

/// The one screen (plan D6, D7): the saved items as cards, newest first, pinned on top. Tap a card to copy it.
struct ClipboardView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(Retention.key, store: AppGroup.defaults) private var retention = Retention.default
    @AppStorage(Accent.key, store: AppGroup.defaults) private var accent = Accent.default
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
                // Inside the safe area, so it sits above the bottom toolbar.
                .overlay(alignment: .bottom) {
                    if showsCopied {
                        Label("Copied", systemImage: "checkmark")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 20)
                            .padding(.vertical, 12)
                            .glassEffect()
                            .padding(.bottom, 16)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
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
                ToolbarItemGroup(placement: .topBarTrailing) {
                    // Its colors are fixed once made: a new accent or appearance makes a new control.
                    PasteControl(
                        color: UIColor(accent.color), style: colorScheme == .dark ? .dark : .light, paste: paste
                    )
                    .id("\(accent)-\(colorScheme)")
                    // Clear History is rare and destructive: one tap away, in the menu.
                    Menu("More", systemImage: "ellipsis") {
                        Button("Clear History…", systemImage: "trash", role: .destructive) { confirmsClear = true }
                            .disabled(clearable == 0)
                    }
                    // On the menu, so the popover points at it, not at the list.
                    .confirmationDialog("Clear History?", isPresented: $confirmsClear, titleVisibility: .visible) {
                        Button("Clear History", role: .destructive) { change { $0.clear() } }
                    } message: {
                        Text("\(clearable) items will be deleted. Pinned items stay.")
                    }
                }
                // Search at the bottom right, within the thumb's reach.
                ToolbarSpacer(.flexible, placement: .bottomBar)
                DefaultToolbarItem(kind: .search, placement: .bottomBar)
            }
            .sheet(isPresented: $showsSettings) { SettingsView() }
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
        // Here, not on the App: an @AppStorage there updated the tint only on the first change. Reaches the sheet too.
        .tint(accent.color)
    }

    /// The items Clear deletes: unpinned and still shown.
    private var clearable: Int {
        items.count { !$0.isPinned && !retention.hasExpired($0, now: .now) }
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
    @State private var showsText = false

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
                if !item.isText { Button("Extract Text") { showsText = true } }
                Button("Delete", action: delete)
            }

            share
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
        .contextMenu {
            Button("Copy", systemImage: "doc.on.doc", action: copy)
            if !item.isText { extractText }
            share
            pinButton
            Button("Delete", systemImage: "trash", role: .destructive, action: delete)
        }
        .swipeActions(edge: .leading) {
            if !item.isText { extractText }
        }
        .swipeActions {
            // Red whatever the accent: the screen's tint would otherwise win over the destructive role.
            Button("Delete", systemImage: "trash", role: .destructive, action: delete).tint(.red)
        }
        .sheet(isPresented: $showsText) { TextSheet(item: item) }
    }

    private var extractText: some View {
        Button("Extract Text", systemImage: "text.viewfinder") { showsText = true }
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

/// The lines of text in an image (plan D10): tap one to copy it, or copy them all. The rows just copied get a checkmark.
private struct TextSheet: View {
    let item: Item
    @Environment(\.dismiss) private var dismiss
    /// Nil while Vision reads the image.
    @State private var lines: [String]?
    /// Vision couldn't read the image: said so, rather than "No Text Found".
    @State private var failed = false
    @State private var copied = IndexSet()
    @State private var copies = 0

    var body: some View {
        NavigationStack {
            List(Array((lines ?? []).enumerated()), id: \.offset) { index, line in
                Button {
                    copy(line, rows: [index])
                } label: {
                    HStack {
                        Text(line).frame(maxWidth: .infinity, alignment: .leading)
                        if copied.contains(index) {
                            Image(systemName: "checkmark").foregroundStyle(.tint)
                        }
                    }
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Copy: \(line)"))
                .accessibilityValue(copied.contains(index) ? String(localized: "Copied") : "")
            }
            .overlay {
                if failed {
                    ContentUnavailableView("Couldn't Read Image", systemImage: "exclamationmark.triangle")
                } else if lines == nil {
                    ProgressView()
                } else if lines?.isEmpty == true {
                    ContentUnavailableView("No Text Found", systemImage: "text.viewfinder")
                }
            }
            .navigationTitle("Text in Image")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Copy All", systemImage: "doc.on.doc") {
                        copy(lines?.joined(separator: "\n") ?? "", rows: IndexSet(integersIn: 0..<(lines?.count ?? 0)))
                    }
                    .disabled(lines?.isEmpty != false)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .sensoryFeedback(.success, trigger: copies)
        .task {
            do {
                lines = try await item.recognizedLines()
            } catch {
                failed = true
            }
        }
    }

    private func copy(_ text: String, rows: IndexSet) {
        UIPasteboard.general.string = text
        copied = rows
        copies += 1
        AccessibilityNotification.Announcement("Copied").post()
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

/// SwiftUI's `PasteButton` always draws a filled background; UIKit's paste control is the same system button (no paste
/// alert, plan D6) and lets the background go, so it looks like the toolbar's other icons: the accent color only.
private struct PasteControl: UIViewRepresentable {
    let color: UIColor
    let style: UIUserInterfaceStyle
    let paste: ([NSItemProvider]) -> Void

    func makeCoordinator() -> Target { Target() }

    func makeUIView(context: Context) -> UIPasteControl {
        let configuration = UIPasteControl.Configuration()
        configuration.displayMode = .iconOnly
        // iOS keeps a paste control opaque (a clear background turns black) and doesn't adapt its colors to dark mode,
        // so it takes a color close to the bar's, resolved for the current appearance.
        configuration.baseBackgroundColor = .secondarySystemBackground.resolvedColor(
            with: UITraitCollection(userInterfaceStyle: style))
        configuration.cornerStyle = .capsule
        configuration.baseForegroundColor = color
        let control = UIPasteControl(configuration: configuration)
        control.target = context.coordinator
        return control
    }

    func updateUIView(_ control: UIPasteControl, context: Context) {
        context.coordinator.paste = paste
    }

    /// What the control pastes into: the types it accepts and what to do with them.
    final class Target: UIResponder {
        var paste: ([NSItemProvider]) -> Void = { _ in }

        override init() {
            super.init()
            pasteConfiguration = UIPasteConfiguration(
                acceptableTypeIdentifiers: [UTType.plainText, .image, .url].map(\.identifier))
        }

        override func paste(itemProviders: [NSItemProvider]) { paste(itemProviders) }
    }
}
