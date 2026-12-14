import AppKit
import Carbon.HIToolbox

enum AppInfo {
    static let name = "YCapture"
    static let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.6"
    static let versionLabel: String = {
        let label = "版本 \(displayVersion())"
        guard let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String,
              !build.isEmpty else { return label }
        return "\(label) (\(build))"
    }()

    static func displayVersion(_ version: String = AppInfo.version) -> String { "v\(version)" }

    static let repositoryURL = URL(string: "https://github.com/Bitzo/YCapture")!
    static let releasesURL = URL(string: "https://github.com/Bitzo/YCapture/releases")!
    static let latestReleaseAPIURL = URL(string: "https://api.github.com/repos/Bitzo/YCapture/releases/latest")!

    static var logo: NSImage {
        if let url = Bundle.main.url(forResource: "YCapture", withExtension: "icns"), let image = NSImage(contentsOf: url) {
            return image
        }
        return menuIcon
    }

    static var menuIcon: NSImage {
        let image = NSImage(size: CGSize(width: 18, height: 18), flipped: false) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            BrandMark.draw(in: context, rect: rect.insetBy(dx: 0.5, dy: 0.5),
                           primary: NSColor.black.cgColor, accent: NSColor.black.cgColor)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = name
        return image
    }
}

enum ShortcutAction: UInt32, CaseIterable {
    case capture = 1, history

    var shortcut: CaptureShortcut? {
        switch self {
        case .capture: AppPreferences.shortcut
        case .history: AppPreferences.historyShortcut
        }
    }
}

struct CaptureShortcut: Codable, Equatable {
    let keyCode: UInt32
    let modifiers: UInt32
    let key: String

    static let standard = Self(keyCode: UInt32(kVK_ANSI_2), modifiers: UInt32(cmdKey | shiftKey | optionKey), key: "2")

    init(keyCode: UInt32, modifiers: UInt32, key: String) {
        self.keyCode = keyCode
        self.modifiers = modifiers
        self.key = key
    }

    init?(event: NSEvent) {
        let flags = event.modifierFlags
        guard flags.contains(.command) || flags.contains(.option) || flags.contains(.control),
              let key = event.characters(byApplyingModifiers: []), !key.isEmpty,
              key.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
        else { return nil }
        keyCode = UInt32(event.keyCode)
        var mask: UInt32 = 0
        if flags.contains(.command) { mask |= UInt32(cmdKey) }
        if flags.contains(.option) { mask |= UInt32(optionKey) }
        if flags.contains(.control) { mask |= UInt32(controlKey) }
        if flags.contains(.shift) { mask |= UInt32(shiftKey) }
        modifiers = mask
        self.key = key
    }

    var title: String {
        var symbols = ""
        for (flag, symbol) in [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")] {
            if modifiers & UInt32(flag) != 0 { symbols.append(symbol) }
        }
        return symbols + (key == " " ? "空格" : key.uppercased())
    }

    var menuModifiers: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if modifiers & UInt32(controlKey) != 0 { flags.insert(.control) }
        if modifiers & UInt32(optionKey) != 0 { flags.insert(.option) }
        if modifiers & UInt32(shiftKey) != 0 { flags.insert(.shift) }
        if modifiers & UInt32(cmdKey) != 0 { flags.insert(.command) }
        return flags
    }
}

enum NameToken: String, CaseIterable, Codable {
    case text, year, shortYear, month, unpaddedMonth, monthName, shortMonthName, day, unpaddedDay
    case hour, unpaddedHour, minute, unpaddedMinute, second, unpaddedSecond

    var format: String {
        switch self {
        case .text: ""
        case .year: "yyyy"
        case .shortYear: "yy"
        case .month: "MM"
        case .unpaddedMonth: "M"
        case .monthName: "MMMM"
        case .shortMonthName: "MMM"
        case .day: "dd"
        case .unpaddedDay: "d"
        case .hour: "HH"
        case .unpaddedHour: "H"
        case .minute: "mm"
        case .unpaddedMinute: "m"
        case .second: "ss"
        case .unpaddedSecond: "s"
        }
    }

    var isMonthName: Bool { self == .monthName || self == .shortMonthName }

    var label: String {
        switch self {
        case .text: "文本或分隔符"
        case .year: "年（完整）"
        case .shortYear: "年（简短）"
        case .month: "月（两位）"
        case .unpaddedMonth: "月（数字）"
        case .monthName: "月（全称）"
        case .shortMonthName: "月（缩写）"
        case .day: "日（两位）"
        case .unpaddedDay: "日（数字）"
        case .hour: "时（两位）"
        case .unpaddedHour: "时（数字）"
        case .minute: "分（两位）"
        case .unpaddedMinute: "分（数字）"
        case .second: "秒（两位）"
        case .unpaddedSecond: "秒（数字）"
        }
    }
}

struct NamePart: Identifiable, Codable, Equatable {
    var id = UUID()
    let token: NameToken
    var text: String = ""
}

enum DuplicateName: String, CaseIterable, Codable {
    case underscore, hyphen, dot, tilde, parentheses

    func suffix(_ index: Int) -> String {
        switch self {
        case .underscore: "_\(index)"
        case .hyphen: "-\(index)"
        case .dot: ".\(index)"
        case .tilde: "~\(index)"
        case .parentheses: " (\(index))"
        }
    }
}

enum MonthLanguage: String, CaseIterable, Codable {
    case english, localized

    var label: String { self == .english ? "英文" : "本地化" }
}

enum MonthLetterCase: String, CaseIterable, Codable {
    case natural, upper, lower

    var label: String {
        switch self {
        case .natural: "默认大小写"
        case .upper: "大写"
        case .lower: "小写"
        }
    }
}

struct NameTemplate: Codable, Equatable {
    var parts: [NamePart]
    var duplicate: DuplicateName = .underscore
    var monthLanguage: MonthLanguage?
    var monthLetterCase: MonthLetterCase?

    static var standard: Self {
        Self(parts: [.init(token: .text, text: "YCapture_"), .init(token: .year), .init(token: .text, text: "-"),
                     .init(token: .month), .init(token: .text, text: "-"), .init(token: .day), .init(token: .text, text: "_"),
                     .init(token: .hour), .init(token: .text, text: "."), .init(token: .minute),
                     .init(token: .text, text: "."), .init(token: .second)])
    }

    func baseName(for date: Date, timeZone: TimeZone = .autoupdatingCurrent) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        let raw = parts.map { part -> String in
            guard part.token != .text else { return part.text }
            formatter.locale = part.token.isMonthName && monthLanguage == .localized
                ? .autoupdatingCurrent : Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = part.token.format
            let value = formatter.string(from: date)
            guard part.token.isMonthName else { return value }
            switch monthLetterCase ?? .natural {
            case .natural: return value
            case .upper: return value.uppercased(with: formatter.locale)
            case .lower: return value.lowercased(with: formatter.locale)
            }
        }.joined()
        let forbidden = CharacterSet(charactersIn: "/:").union(.controlCharacters)
        let safe = raw.components(separatedBy: forbidden).joined(separator: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        var shortened = ""
        var bytes = 0
        for character in safe {
            bytes += String(character).utf8.count
            if bytes > 220 { break }
            shortened.append(character)
        }
        return shortened.isEmpty ? AppInfo.name : shortened
    }

    func availablePNGName(for date: Date, in directory: URL) -> String {
        let stem = baseName(for: date)
        var sequence = 0
        var candidate = pngName(stem: stem, sequence: sequence)
        while FileManager.default.fileExists(atPath: directory.appendingPathComponent(candidate).path) {
            sequence += 1
            candidate = pngName(stem: stem, sequence: sequence)
        }
        return candidate
    }

    func writePNG(_ data: Data, for date: Date, in directory: URL) throws {
        let stem = baseName(for: date)
        var sequence = 0
        while true {
            let url = directory.appendingPathComponent(pngName(stem: stem, sequence: sequence))
            do {
                try data.write(to: url, options: .withoutOverwriting)
                return
            } catch let error as CocoaError where error.code == .fileWriteFileExists {
                sequence += 1
            }
        }
    }

    private func pngName(stem: String, sequence: Int) -> String {
        let suffix = sequence == 0 ? "" : duplicate.suffix(sequence)
        return "\(stem)\(suffix).png"
    }
}

enum AppPreferences {
    static var shortcut: CaptureShortcut {
        get { read(CaptureShortcut.self, "settings.captureShortcut") ?? .standard }
        set { write(newValue, "settings.captureShortcut") }
    }

    static var historyShortcut: CaptureShortcut? {
        get { read(CaptureShortcut.self, "settings.historyShortcut") }
        set {
            if let newValue { write(newValue, "settings.historyShortcut") }
            else { UserDefaults.standard.removeObject(forKey: "settings.historyShortcut") }
        }
    }

    static var nameTemplate: NameTemplate {
        get { read(NameTemplate.self, "settings.filename") ?? .standard }
        set { write(newValue, "settings.filename") }
    }

    static var saveFolder: URL {
        get {
            if let path = UserDefaults.standard.string(forKey: "settings.saveFolder") {
                return URL(fileURLWithPath: path, isDirectory: true)
            }
            return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        }
        set { UserDefaults.standard.set(newValue.path, forKey: "settings.saveFolder") }
    }

    static var showMenuBarIcon: Bool {
        get { UserDefaults.standard.object(forKey: "settings.showMenuBarIcon") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "settings.showMenuBarIcon") }
    }

    static var confirmSaveLocation: Bool {
        get { UserDefaults.standard.object(forKey: "settings.confirmSaveLocation") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "settings.confirmSaveLocation") }
    }

    static var autoDownloadUpdates: Bool {
        get { UserDefaults.standard.object(forKey: "settings.autoDownloadUpdates") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "settings.autoDownloadUpdates") }
    }

    static var skippedVersion: String? {
        get { UserDefaults.standard.string(forKey: "updates.skippedVersion") }
        set { UserDefaults.standard.set(newValue, forKey: "updates.skippedVersion") }
    }

    private static func read<Value: Decodable>(_ type: Value.Type, _ key: String) -> Value? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private static func write<Value: Encodable>(_ value: Value, _ key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}

extension NSWindow {
    func centerOnActiveScreen() {
        layoutIfNeeded()
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) })
            ?? NSScreen.main
            ?? NSScreen.screens.first
        guard let visible = screen?.visibleFrame else {
            center()
            return
        }
        let origin = CGPoint(
            x: (visible.midX - frame.width / 2).rounded(),
            y: (visible.midY - frame.height / 2).rounded()
        )
        setFrameOrigin(origin)
    }
}
