import Foundation
import NaturalLanguage
import Translation

struct TranslateLanguage: Identifiable, Hashable {
    let language: Locale.Language

    var id: String { language.maximalIdentifier }

    var name: String {
        let code = language.languageCode?.identifier ?? language.minimalIdentifier
        if let region = language.region?.identifier,
           let localized = Locale.current.localizedString(forIdentifier: "\(code)-\(region)") {
            return localized
        }
        return Locale.current.localizedString(forLanguageCode: code)
            ?? Locale.current.localizedString(forIdentifier: language.minimalIdentifier)
            ?? language.minimalIdentifier
    }
}

enum Translator {
    private static let targetKey = "translate.targetLanguage"

    static func supportedLanguages() async -> [TranslateLanguage] {
        let languages = await LanguageAvailability().supportedLanguages
        return languages
            .map { TranslateLanguage(language: $0) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func savedTarget() -> Locale.Language? {
        guard let identifier = UserDefaults.standard.string(forKey: targetKey), !identifier.isEmpty else {
            return nil
        }
        return Locale.Language(identifier: identifier)
    }

    static func saveTarget(_ language: Locale.Language) {
        UserDefaults.standard.set(language.maximalIdentifier, forKey: targetKey)
    }

    /// Picks a target language: the last one chosen, otherwise the Mac's preferred language.
    /// If the copied text is already in that language, English is used, or another supported language if English is the source.
    static func defaultTarget(for sourceText: String, supported: [Locale.Language]) -> Locale.Language {
        let source = detectLanguage(of: sourceText)
        if let saved = savedTarget(), let matched = matching(saved, in: supported), !sameLanguage(matched, source) {
            return matched
        }
        let preferred = preferredLanguage(in: supported)
        if !sameLanguage(preferred, source) {
            return preferred
        }
        if let english = matching(Locale.Language(identifier: "en"), in: supported), !sameLanguage(english, source) {
            return english
        }
        return supported.first { !sameLanguage($0, source) } ?? preferred
    }

    static func detectLanguage(of text: String) -> Locale.Language? {
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let language = recognizer.dominantLanguage, language != .undetermined else { return nil }
        return Locale.Language(identifier: language.rawValue)
    }

    static func matching(_ language: Locale.Language, in supported: [Locale.Language]) -> Locale.Language? {
        if let exact = supported.first(where: { $0.maximalIdentifier == language.maximalIdentifier }) {
            return exact
        }
        if let minimal = supported.first(where: { $0.minimalIdentifier == language.minimalIdentifier }) {
            return minimal
        }
        let code = language.languageCode?.identifier
        return supported.first { $0.languageCode?.identifier == code }
    }

    static func sameLanguage(_ lhs: Locale.Language?, _ rhs: Locale.Language?) -> Bool {
        guard let lhs, let rhs else { return false }
        if lhs.maximalIdentifier == rhs.maximalIdentifier { return true }
        return lhs.languageCode?.identifier != nil && lhs.languageCode?.identifier == rhs.languageCode?.identifier
    }

    static func displayName(for language: Locale.Language?) -> String {
        guard let language else { return "Detect language" }
        return TranslateLanguage(language: language).name
    }

    private static func preferredLanguage(in supported: [Locale.Language]) -> Locale.Language {
        for identifier in Locale.preferredLanguages {
            if let matched = matching(Locale.Language(identifier: identifier), in: supported) {
                return matched
            }
        }
        if let english = matching(Locale.Language(identifier: "en"), in: supported) {
            return english
        }
        return supported.first ?? Locale.Language(identifier: "en")
    }
}
