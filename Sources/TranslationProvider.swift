import Translation

// Keep discovery, download consent, translation and the hardware probe on
// one strategy. The framework falls back when high fidelity is unavailable.
enum TranslationProvider {
    static func status(from: Tongue, to: Tongue) async -> LanguageAvailability.Status {
        let availability: LanguageAvailability
        if #available(macOS 26.4, *) {
            availability = LanguageAvailability(preferredStrategy: .highFidelity)
        } else {
            availability = LanguageAvailability()
        }
        return await availability.status(from: from.translationLanguage, to: to.translationLanguage)
    }

    static func configuration(for pair: Direction) -> TranslationSession.Configuration {
        let from = pair.from.translationLanguage, to = pair.to.translationLanguage
        if #available(macOS 26.4, *) {
            return .init(source: from, target: to, preferredStrategy: .highFidelity)
        }
        return .init(source: from, target: to)
    }

    static func installed(from: Tongue, to: Tongue) -> TranslationSession {
        let source = from.translationLanguage, target = to.translationLanguage
        if #available(macOS 26.4, *) {
            return TranslationSession(installedSource: source, target: target, preferredStrategy: .highFidelity)
        }
        return TranslationSession(installedSource: source, target: target)
    }
}
