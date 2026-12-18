import Foundation

@main
struct LocalizationTests {
    static func main() throws {
        let source = CommandLine.arguments.dropFirst().first ?? "Sources/YCapture/Languages"
        let directory = URL(fileURLWithPath: source, isDirectory: true)
        let builtIn = LanguageCatalog(directory: directory)
        precondition(builtIn.resolve(["zh-CN"]) == "zh-Hans")
        precondition(builtIn.resolve(["zh-Hans-SG"]) == "zh-Hans")
        precondition(builtIn.resolve(["zh-TW"]) == "en")
        precondition(builtIn.resolve(["en-GB", "zh-Hans"]) == "en")
        precondition(builtIn.resolve(["ja-JP", "zh-CN"]) == "zh-Hans")
        precondition(builtIn.resolve(["ja-JP"]) == "en")
        precondition(builtIn.template("capture.title", language: "en") == "Capture")
        precondition(builtIn.template("capture.title", language: "zh-Hans") == "截图")
        precondition(builtIn.languages["en"]?.strings.keys.sorted() == builtIn.languages["zh-Hans"]?.strings.keys.sorted())

        let temporary = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }
        try FileManager.default.copyItem(at: directory.appending(path: "en.json"), to: temporary.appending(path: "en.json"))
        try #"{"name":"Français","strings":{"capture.title":"Capture d’écran","common.close":""}}"#
            .write(to: temporary.appending(path: "fr.json"), atomically: true, encoding: .utf8)
        try "invalid JSON".write(to: temporary.appending(path: "xx.json"), atomically: true, encoding: .utf8)

        let extra = LanguageCatalog(directory: temporary)
        precondition(Set(extra.languages.keys) == ["en", "fr"])
        precondition(extra.resolve(["fr-CA"]) == "fr")
        precondition(extra.template("capture.title", language: "fr") == "Capture d’écran")
        precondition(extra.template("common.copy", language: "fr") == "Copy")
        precondition(extra.template("common.close", language: "fr") == "Close")
        precondition(L10n.render("{1} · {0} · {1}%", arguments: ["⌘Z {1}", "50"]) == "50 · ⌘Z {1} · 50%")
        precondition(L10n.render("版本 {0}", arguments: ["v0.6"]) == "版本 v0.6")

        print("Localization tests passed")
    }
}
