import AppKit
import Combine
import PebloCore

enum ThemeCategory: Equatable {
    case light
    case dark
}

struct ThemeMetadata: Identifiable, Equatable {
    let id: String
    let category: ThemeCategory
    let englishName: String

    var localizationKey: String { "Theme.\(id)" }
}

struct SettingsValues: Codable, Equatable {
    var language = "System"
    var autoReload = true
    var restoreWindows = true
    var largeDocumentKB = 512
    var appearance = "System"
    var lightTheme = "github-light"
    var darkTheme = "github-dark"
    var render = RenderPreferences()
    var export = ExportOptions()
    var revealExport = false
    var printMargin: Double?

    private enum CodingKeys: String, CodingKey {
        case language
        case autoReload
        case restoreWindows
        case largeDocumentKB
        case appearance
        case lightTheme
        case darkTheme
        case render
        case export
        case revealExport
        case printMargin
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        language = try container.decode(String.self, forKey: .language)
        autoReload = try container.decode(Bool.self, forKey: .autoReload)
        restoreWindows = try container.decode(Bool.self, forKey: .restoreWindows)
        largeDocumentKB = try container.decode(Int.self, forKey: .largeDocumentKB)
        appearance = try container.decode(String.self, forKey: .appearance)
        render = try container.decode(RenderPreferences.self, forKey: .render)
        let legacyTheme = render.theme
        let decodedLightTheme = try container.decodeIfPresent(String.self, forKey: .lightTheme)
        let decodedDarkTheme = try container.decodeIfPresent(String.self, forKey: .darkTheme)
        lightTheme = decodedLightTheme ?? (Self.lightThemes.contains(legacyTheme) ? legacyTheme : "github-light")
        darkTheme = decodedDarkTheme ?? (Self.darkThemes.contains(legacyTheme) ? legacyTheme : "github-dark")
        export = try container.decode(ExportOptions.self, forKey: .export)
        revealExport = try container.decode(Bool.self, forKey: .revealExport)
        printMargin = try container.decodeIfPresent(Double.self, forKey: .printMargin)
    }

    static let themeMetadata = [
        ThemeMetadata(id: "github-light", category: .light, englishName: "GitHub Light"),
        ThemeMetadata(id: "classic-serif", category: .light, englishName: "Classic Serif"),
        ThemeMetadata(id: "academic-paper", category: .light, englishName: "Academic Paper"),
        ThemeMetadata(id: "tech-spec", category: .light, englishName: "Technical Spec"),
        ThemeMetadata(id: "apple-hig-light", category: .light, englishName: "Apple HIG Light"),
        ThemeMetadata(id: "editorial-magazine", category: .light, englishName: "Editorial Magazine"),
        ThemeMetadata(id: "minimal-zen", category: .light, englishName: "Minimal Zen"),
        ThemeMetadata(id: "nord-light", category: .light, englishName: "Nord Light"),
        ThemeMetadata(id: "solarized-light", category: .light, englishName: "Solarized Light"),
        ThemeMetadata(id: "catppuccin-latte", category: .light, englishName: "Catppuccin Latte"),
        ThemeMetadata(id: "gruvbox-light", category: .light, englishName: "Gruvbox Light"),
        ThemeMetadata(id: "sepia-reading", category: .light, englishName: "Sepia Reading"),
        ThemeMetadata(id: "github-dark", category: .dark, englishName: "GitHub Dark"),
        ThemeMetadata(id: "apple-hig-dark", category: .dark, englishName: "Apple HIG Dark"),
        ThemeMetadata(id: "nord-dark", category: .dark, englishName: "Nord Dark"),
        ThemeMetadata(id: "solarized-dark", category: .dark, englishName: "Solarized Dark"),
        ThemeMetadata(id: "catppuccin-mocha", category: .dark, englishName: "Catppuccin Mocha"),
        ThemeMetadata(id: "dracula", category: .dark, englishName: "Dracula"),
        ThemeMetadata(id: "tokyo-night", category: .dark, englishName: "Tokyo Night"),
        ThemeMetadata(id: "one-dark", category: .dark, englishName: "One Dark"),
        ThemeMetadata(id: "gruvbox-dark", category: .dark, englishName: "Gruvbox Dark"),
        ThemeMetadata(id: "rose-pine", category: .dark, englishName: "Rosé Pine"),
    ]
    static let lightThemes = themeMetadata.filter { $0.category == .light }.map(\.id)
    static let darkThemes = themeMetadata.filter { $0.category == .dark }.map(\.id)

    static func themes(in category: ThemeCategory) -> [ThemeMetadata] {
        themeMetadata.filter { $0.category == category }
    }

    var effectiveLanguage: String { ReaderLanguage.resolve(language) }
    var locale: Locale { Locale(identifier: effectiveLanguage) }

    func localized(_ key: String) -> String {
        localizedString(forKey: key, language: effectiveLanguage)
            ?? localizedString(forKey: key, language: "en")
            ?? key
    }

    func themeDisplayName(for id: String) -> String {
        let metadata = Self.themeMetadata.first { $0.id == id }
        let fallback = metadata?.englishName ?? Self.readableThemeName(id)
        guard let localized = localizedString(forKey: metadata?.localizationKey ?? "Theme.\(id)", language: effectiveLanguage) else {
            return fallback
        }
        return localized
    }

    private func localizedString(forKey key: String, language: String) -> String? {
        for bundle in [Bundle(for: AppDelegate.self), Bundle.main] {
            guard let path = bundle.path(forResource: language, ofType: "lproj"), let localizedBundle = Bundle(path: path) else {
                continue
            }
            let value = localizedBundle.localizedString(forKey: key, value: nil, table: nil)
            if value != key { return value }
        }
        return nil
    }

    private static func readableThemeName(_ id: String) -> String {
        let words = id.split { $0 == "-" || $0 == "_" || $0 == " " }.map(String.init)
        guard !words.isEmpty else { return "Custom Theme" }
        return words.map { word in
            word.prefix(1).uppercased() + word.dropFirst().lowercased()
        }.joined(separator: " ")
    }
    func resolved(dark: Bool, zoom: Double?) -> RenderPreferences {
        var result = render
        result.theme = (appearance == "Dark" || appearance == "System" && dark) ? darkTheme : lightTheme
        result.zoom = zoom ?? render.zoom
        result.largeDocumentKB = largeDocumentKB
        result.language = effectiveLanguage
        result.printBackground = export.printBackground
        return result
    }
}

final class Preferences: ObservableObject {
    static let shared: Preferences = {
        #if DEBUG
        if let id = ProcessInfo.processInfo.environment["PEBLO_TEST_SESSION"], UUID(uuidString: id) != nil,
           let suite = UserDefaults(suiteName: "Peblo.UITests." + id) { return Preferences(defaults: suite) }
        #endif
        return Preferences()
    }()
    let defaults: UserDefaults
    private let key = "Peblo.preferences"
    @Published var values: SettingsValues {
        didSet { save() }
    }
    private func save() {
        if let data = try? JSONEncoder().encode(values) { defaults.set(data, forKey: key) }
    }
    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        values =
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(SettingsValues.self, from: $0) }
            ?? SettingsValues()
    }
}
