import Foundation

public enum ReaderLanguage {
    public static func resolve(_ selection: String = "System", preferred: [String] = Locale.preferredLanguages) -> String {
        if selection != "System" {
            return supportedLanguage(selection) ?? "en"
        }
        return preferred.lazy.compactMap(supportedLanguage).first ?? "en"
    }

    private static func supportedLanguage(_ identifier: String) -> String? {
        let normalized = identifier.replacingOccurrences(of: "_", with: "-")
        let locale = Locale(identifier: normalized)
        guard let language = locale.language.languageCode?.identifier.lowercased() else { return nil }
        if language == "en" { return "en" }
        guard language == "zh" else { return nil }
        if locale.language.script?.identifier.caseInsensitiveCompare("Hans") == .orderedSame ||
            locale.region?.identifier.caseInsensitiveCompare("CN") == .orderedSame ||
            locale.region?.identifier.caseInsensitiveCompare("SG") == .orderedSame {
            return "zh-Hans"
        }
        return nil
    }
}
