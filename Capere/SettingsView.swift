import CapereKit
import SwiftUI

/// Settings (plan D7), in the order AGENTS.md sets: Clipboard, Appearance, About.
struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(Retention.key, store: AppGroup.defaults) private var retention = Retention.default
    @AppStorage(Accent.key, store: AppGroup.defaults) private var accent = Accent.default

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Delete Items After", selection: $retention) {
                        ForEach(Retention.allCases, id: \.self) { Text($0.title) }
                    }
                } header: {
                    Text("Clipboard")
                } footer: {
                    Text("Pinned items are never deleted.")
                }

                Section("Appearance") {
                    AccentPalette(selection: $accent)
                }

                Section("About") {
                    LabeledContent("Version", value: Self.version)
                    Link("Source Code", destination: URL(string: "https://github.com/adrhem/capere")!)
                    Link("MIT License", destination: URL(string: "https://github.com/adrhem/capere/blob/main/LICENSE")!)
                    LabeledContent("Made by", value: "adrhem")
                }

                #if DEBUG
                    Section("Debug") {
                        NavigationLink("Extension Log") { ExtensionLogView() }
                    }
                #endif
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                }
            }
        }
    }

    private static let version: String = {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }()
}

/// The presets as swatches, the way Reminders picks a list's color: a color is easier to choose by sight than by name.
private struct AccentPalette: View {
    @Binding var selection: Accent

    var body: some View {
        HStack {
            ForEach(Accent.allCases) { accent in
                Button {
                    selection = accent
                } label: {
                    Circle()
                        .fill(accent.color)
                        .frame(width: 28, height: 28)
                        .padding(4)
                        .overlay {
                            if accent == selection {
                                Circle().strokeBorder(accent.color, lineWidth: 2)
                            }
                        }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .accessibilityLabel(Text(accent.name))
                .accessibilityAddTraits(accent == selection ? .isSelected : [])
            }
        }
        .padding(.vertical, 4)
    }
}

extension Retention {
    var title: LocalizedStringResource {
        switch self {
        case .fifteenMinutes: "15 Minutes"
        case .oneHour: "1 Hour"
        case .oneDay: "1 Day"
        case .never: "Never"
        }
    }
}

#if DEBUG
    /// What the extensions logged on each save (types, sizes, timing; never the content). Debug builds only.
    private struct ExtensionLogView: View {
        @State private var log = ""
        // Written by DebugLog in CapereAction/Saver.swift.
        private let url = AppGroup.containerURL()?.appending(path: "extension-log.txt")

        var body: some View {
            ScrollView {
                Text(log.isEmpty ? "Empty" : log)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
            }
            .navigationTitle("Extension Log")
            .toolbar {
                Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = log }
                Button("Clear", systemImage: "trash", role: .destructive) {
                    if let url { try? FileManager.default.removeItem(at: url) }
                    log = ""
                }
            }
            .onAppear {
                log = url.flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
            }
        }
    }
#endif
