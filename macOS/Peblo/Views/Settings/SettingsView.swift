import SwiftUI
import PebloCore

struct SettingsView: View {
    @ObservedObject private var preferences = Preferences.shared
    private enum Pane: String { case general, appearance, rendering, export, permissions }
    @State private var pane: Pane? = .general
    private let fonts = NSFontManager.shared.availableFontFamilies.sorted()
    var body: some View {
        HStack(spacing: 0) {
            List(selection: $pane) {
                row(.general, "General", "gear")
                row(.appearance, "Appearance", "textformat")
                row(.rendering, "Rendering", "doc.richtext")
                row(.export, "Export", "square.and.arrow.down")
                row(.permissions, "Permissions & Privacy", "hand.raised")
            }
            .listStyle(.sidebar)
            .frame(width: 210)
            Divider()
            detail.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .formStyle(.grouped)
        .frame(width: 800, height: 510)
        .environment(\.locale, preferences.values.locale)
    }
    private func row(_ item: Pane, _ title: LocalizedStringKey, _ icon: String) -> some View {
        Label(title, systemImage: icon)
            .accessibilityIdentifier("settings-tab-\(item.rawValue)")
            .tag(item)
    }
    @ViewBuilder private var detail: some View {
        switch pane ?? .general {
        case .general:
            Form {
                Picker("Language", selection: $preferences.values.language) {
                    Text("System").tag("System")
                    Text("English").tag("en")
                    Text("简体中文").tag("zh-Hans")
                }.accessibilityIdentifier("Language")
                Toggle("Reload when the file changes", isOn: $preferences.values.autoReload)
                Picker("On startup", selection: $preferences.values.restoreWindows) {
                    Text("Restore previous windows").tag(true)
                    Text("Show Welcome").tag(false)
                }.accessibilityIdentifier("Startup")
                Stepper(
                    "Large document threshold (KB)  \(preferences.values.largeDocumentKB)",
                    value: $preferences.values.largeDocumentKB, in: 64...16384, step: 64)
            }
        case .appearance:
            Form {
                choices("Appearance", $preferences.values.appearance, ["System", "Light", "Dark"])
                themeChoices("Light theme", $preferences.values.lightTheme, .light)
                themeChoices("Dark theme", $preferences.values.darkTheme, .dark)
                Picker("Content width", selection: $preferences.values.render.contentWidth) {
                    Text("Adaptive").tag(Optional(0))
                    Text("Compact · 680 px").tag(Optional(680))
                    Text("Medium · 820 px").tag(Optional(820))
                    Text("Wide · 1080 px").tag(Optional(1080))
                    Text("Full").tag(nil as Int?)
                }.accessibilityIdentifier("Content width")
                HStack {
                    Slider(value: $preferences.values.render.zoom, in: 0.5...2, step: 0.05) { Text("Default zoom") }
                    Text(preferences.values.render.zoom, format: .percent).monospacedDigit()
                }
                choices("Body Latin", $preferences.values.render.bodyFont, ["system-ui"] + fonts)
                choices("Body Chinese", $preferences.values.render.chineseFont, fonts)
                choices("Code", $preferences.values.render.codeFont, ["monospace"] + fonts)
            }
        case .rendering:
            Form {
                Toggle("Show line numbers", isOn: $preferences.values.render.lineNumbers).accessibilityIdentifier("LineNumbers")
                Toggle("Wrap long code lines", isOn: $preferences.values.render.wrapCode)
                Toggle("Show frontmatter card", isOn: $preferences.values.render.showFrontmatter)
                Section("Diagram engines") {
                    ForEach(["mermaid", "vega", "graphviz", "drawio", "canvas", "infographic", "plantuml", "echarts", "svg"], id: \.self) { engine in
                        Toggle(
                            ["mermaid": "Mermaid", "vega": "Vega", "graphviz": "Graphviz", "drawio": "draw.io", "canvas": "Canvas", "infographic": "Infographic", "plantuml": "PlantUML", "echarts": "ECharts", "svg": "SVG"][engine] ?? engine.capitalized,
                            isOn: Binding(
                                get: { !preferences.values.render.disabledDiagrams.contains(engine) },
                                set: { on in
                                    let keys = engine == "vega" ? [engine, "vega-lite"] : [engine]
                                    preferences.values.render.disabledDiagrams.removeAll { keys.contains($0) }
                                    if !on { preferences.values.render.disabledDiagrams += keys }
                                }))
                    }
                }
            }
        case .export:
            Form {
                choices("PDF paper size", $preferences.values.export.paperSize, ["A4", "Letter"])
                Picker("Print margins", selection: Binding(get: { preferences.values.printMargin ?? 36 }, set: { preferences.values.printMargin = $0 })) {
                    Text("Narrow (18 pt)").tag(18.0)
                    Text("Standard (36 pt)").tag(36.0)
                    Text("Wide (72 pt)").tag(72.0)
                }
                Toggle("Print backgrounds", isOn: $preferences.values.export.printBackground)
                Picker("Word diagram resolution", selection: $preferences.values.export.imageScale) {
                    Text("Standard (2×)").tag(2)
                    Text("High (3×)").tag(3)
                }.accessibilityIdentifier("Word diagram resolution")
                Toggle("Reveal in Finder after export", isOn: $preferences.values.revealExport)
            }
        case .permissions:
            PermissionsPane()
        }
    }
    private func choices(_ label: String, _ selection: Binding<String>, _ values: [String]) -> some View {
        Picker(LocalizedStringKey(label), selection: selection) { ForEach(values, id: \.self) { Text(preferences.values.localized($0)).tag($0) } }
            .accessibilityIdentifier(label)
    }
    private func themeChoices(_ label: String, _ selection: Binding<String>, _ category: ThemeCategory) -> some View {
        Picker(LocalizedStringKey(label), selection: selection) {
            ForEach(SettingsValues.themes(in: category)) { theme in
                Text(preferences.values.themeDisplayName(for: theme.id)).tag(theme.id)
            }
        }.accessibilityIdentifier(label)
    }
}

private struct PermissionsPane: View {
    @Environment(\.appearsActive) private var appearsActive
    @State private var folders = WindowManager.shared.vault.list()
    @State private var selected: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Permissions & Privacy")
                    .font(.title2.weight(.semibold))
                    .accessibilityAddTraits(.isHeader)
                Text("Folder access lets Peblo load local images and open linked Markdown files.")
                    .foregroundStyle(.secondary)
            }
            GroupBox {
                VStack(spacing: 0) {
                    folderList
                    Divider()
                    HStack {
                        Button("Authorize Folder…") { WindowManager.shared.authorize(for: nil) }
                            .buttonStyle(.borderedProminent)
                            .accessibilityLabel("Add Folder")
                        Button("Revoke Access", action: revoke)
                            .accessibilityLabel("Revoke Folder")
                            .disabled(selected == nil)
                        Spacer()
                    }
                    .padding(6)
                }
            }
            Text("Documents are rendered locally. Peblo works offline and collects no reading data.")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .onReceive(NotificationCenter.default.publisher(for: .init("Peblo.permissions"))) { _ in
            reloadFolders()
        }
        // Opening a folder in the reader also grants access, even while Settings is closed.
        .onChange(of: appearsActive) { active in
            if active { reloadFolders() }
        }
    }

    @ViewBuilder private var folderList: some View {
        if folders.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "folder")
                    .font(.largeTitle)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text("No folders authorized").font(.headline)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(folders, id: \.self, selection: $selected) { url in
                VStack(alignment: .leading, spacing: 2) {
                    Text(url.lastPathComponent)
                        .font(.body.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(url.path)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .accessibilityLabel(Text(url.path))
                }
                .padding(.vertical, 3)
                .help(url.path)
                .tag(url)
            }
            .scrollContentBackground(.hidden)
            .accessibilityLabel("Authorized folders")
        }
    }

    private func reloadFolders() {
        folders = WindowManager.shared.vault.list()
        if let selected, !folders.contains(selected) { self.selected = nil }
    }

    private func revoke() {
        guard let selected else { return }
        WindowManager.shared.vault.remove(folder: selected)
        WindowManager.shared.permissionsChanged()
    }
}
