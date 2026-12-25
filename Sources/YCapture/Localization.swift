import Foundation

struct LanguageCatalog {
    struct Language: Decodable {
        let name: String
        let strings: [String: String]
    }

    static let fallback = "en"
    let languages: [String: Language]

    init(directory: URL?) {
        let files = directory.flatMap {
            try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)
        } ?? []
        let decoder = JSONDecoder()
        var languages: [String: Language] = [:]
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let language = try? decoder.decode(Language.self, from: data),
                  !language.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  !language.strings.isEmpty else { continue }
            languages[file.deletingPathExtension().lastPathComponent] = language
        }
        self.languages = languages
    }

    func resolve(_ preferences: [String]) -> String {
        let available = languages.keys.sorted()
        let candidates = available.map { ($0, Locale.Language(identifier: $0)) }
        for preference in preferences {
            let preferred = Locale.Language(identifier: preference)
            if let exact = available.first(where: { $0.caseInsensitiveCompare(preference) == .orderedSame }) {
                return exact
            }
            if let equivalent = candidates.first(where: { $0.1.maximalIdentifier == preferred.maximalIdentifier }) {
                return equivalent.0
            }
            let matching = candidates.filter {
                $0.1.languageCode == preferred.languageCode && $0.1.script == preferred.script
            }
            if let general = matching.first(where: { $0.1.region == nil && $0.0.contains("-") })
                ?? matching.first(where: { $0.0 == preferred.languageCode?.identifier })
                ?? matching.first {
                return general.0
            }
        }
        return Self.fallback
    }

    func template(_ key: String, language: String) -> String {
        if let value = languages[language]?.strings[key], !value.isEmpty { return value }
        return languages[Self.fallback]?.strings[key] ?? key
    }
}

enum L10n {
    private static let preferenceKey = "interfaceLanguage"
    private static let catalog = LanguageCatalog(
        directory: resourceBundle.resourceURL?.appendingPathComponent("Languages", isDirectory: true)
    )
    private static let systemLanguage = catalog.resolve(Locale.preferredLanguages)
    private static let placeholder = try! NSRegularExpression(pattern: #"\{([0-9]+)\}"#)

    private static var resourceBundle: Bundle {
        #if SWIFT_PACKAGE
        .module
        #else
        .main
        #endif
    }

    static var availableLanguages: [(code: String, name: String)] {
        catalog.languages.map { (code: $0.key, name: $0.value.name) }.sorted {
            let order = $0.name.localizedStandardCompare($1.name)
            return order == .orderedSame ? $0.code < $1.code : order == .orderedAscending
        }
    }

    static var selection: String? {
        guard let saved = UserDefaults.standard.string(forKey: preferenceKey),
              catalog.languages[saved] != nil else { return nil }
        return saved
    }

    static var locale: Locale {
        Locale(identifier: selection ?? systemLanguage)
    }

    static func select(_ code: String?) {
        if let code, catalog.languages[code] != nil {
            UserDefaults.standard.set(code, forKey: preferenceKey)
        } else {
            UserDefaults.standard.removeObject(forKey: preferenceKey)
        }
    }

    static func text(_ key: String, _ arguments: any CustomStringConvertible...) -> String {
        let template = catalog.template(key, language: selection ?? systemLanguage)
        return render(template, arguments: arguments.map(\.description))
    }

    static func render(_ template: String, arguments: [String]) -> String {
        guard !arguments.isEmpty else { return template }
        let source = template as NSString
        let result = NSMutableString(string: template)
        for match in placeholder.matches(in: template, range: NSRange(location: 0, length: source.length)).reversed() {
            guard let index = Int(source.substring(with: match.range(at: 1))), arguments.indices.contains(index) else {
                continue
            }
            result.replaceCharacters(in: match.range, with: arguments[index])
        }
        return result as String
    }
}
