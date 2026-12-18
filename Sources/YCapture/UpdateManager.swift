import AppKit
import SwiftUI

struct AppVersion: Comparable, Equatable {
    let raw: String
    let components: [Int]

    init(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let stripped = trimmed.hasPrefix("v") || trimmed.hasPrefix("V") ? String(trimmed.dropFirst()) : trimmed
        self.raw = stripped
        let parts = stripped.split(separator: ".", omittingEmptySubsequences: false).map { part -> Int in
            let digits = part.prefix { $0.isASCII && $0.isNumber }
            return Int(digits) ?? 0
        }
        self.components = parts.isEmpty ? [0] : parts
    }

    static func < (lhs: Self, rhs: Self) -> Bool {
        let count = max(lhs.components.count, rhs.components.count)
        for index in 0..<count {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return left < right }
        }
        return false
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        !(lhs < rhs) && !(rhs < lhs)
    }
}

struct ReleaseAsset: Equatable {
    let name: String
    let downloadURL: URL
    let size: Int64
}

struct ReleaseUpdate: Equatable {
    let version: String
    let tagName: String
    let notes: String
    let pageURL: URL
    let asset: ReleaseAsset?
}

func currentBuildArchitecture() -> String {
    #if arch(arm64)
    return "arm64"
    #elseif arch(x86_64)
    return "x86_64"
    #else
    return "arm64"
    #endif
}

func selectPreferredDMGAsset(from assets: [ReleaseAsset], arch: String = currentBuildArchitecture()) -> ReleaseAsset? {
    let dmgAssets = assets.filter {
        $0.downloadURL.scheme?.lowercased() == "https" && $0.name.lowercased().hasSuffix(".dmg")
    }
    let normalizedArch = arch.lowercased()
    if let exact = dmgAssets.first(where: { $0.name.lowercased().contains(normalizedArch) }) {
        return exact
    }
    if let universal = dmgAssets.first(where: { $0.name.lowercased().contains("universal") }) {
        return universal
    }
    let oppositeArch = normalizedArch == "arm64" ? "x86_64" : "arm64"
    return dmgAssets.first { !$0.name.lowercased().contains(oppositeArch) }
}

private struct GitHubReleaseResponse: Decodable {
    struct Asset: Decodable {
        let name: String
        let browserDownloadURL: URL
        let size: Int64

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
            case size
        }
    }

    let tagName: String
    let htmlURL: URL
    let body: String?
    let draft: Bool
    let prerelease: Bool
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tagName = "tag_name"
        case htmlURL = "html_url"
        case body, draft, prerelease, assets
    }

    func toReleaseUpdate() -> ReleaseUpdate {
        let version = AppVersion(tagName).raw
        let parsedAssets = assets.map {
            ReleaseAsset(name: $0.name, downloadURL: $0.browserDownloadURL, size: $0.size)
        }
        return ReleaseUpdate(
            version: version,
            tagName: tagName,
            notes: (body ?? "").trimmingCharacters(in: .whitespacesAndNewlines),
            pageURL: htmlURL,
            asset: selectPreferredDMGAsset(from: parsedAssets)
        )
    }
}

private enum UpdateCheckOutcome {
    case upToDate
    case available(ReleaseUpdate)
    case noReleases
}

private enum DownloadError: LocalizedError {
    case invalidResponse
    case invalidSize
    case cancelled

    var errorDescription: String? {
        switch self {
        case .invalidResponse: L10n.text("update.error.response")
        case .invalidSize: L10n.text("update.error.size")
        case .cancelled: L10n.text("update.error.cancelled")
        }
    }
}

private final class DMGDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let destination: URL
    private let expectedSize: Int64
    private let onProgress: @Sendable (Int64, Int64) -> Void
    private let lock = NSLock()
    private var completion: ((Result<URL, Error>) -> Void)?
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var finished = false

    init(destination: URL, expectedSize: Int64,
         onProgress: @escaping @Sendable (Int64, Int64) -> Void,
         completion: @escaping @Sendable (Result<URL, Error>) -> Void) {
        self.destination = destination
        self.expectedSize = expectedSize
        self.onProgress = onProgress
        self.completion = completion
        super.init()
    }

    func start(from url: URL) {
        let config = URLSessionConfiguration.default
        config.waitsForConnectivity = false
        config.timeoutIntervalForRequest = 30
        let urlSession = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        let downloadTask = urlSession.downloadTask(with: url)
        lock.lock()
        session = urlSession
        task = downloadTask
        lock.unlock()
        downloadTask.resume()
    }

    func cancel() {
        lock.lock()
        let activeTask = task
        let activeSession = session
        lock.unlock()
        activeTask?.cancel()
        activeSession?.invalidateAndCancel()
        finish(with: .failure(DownloadError.cancelled))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        onProgress(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        do {
            if let http = downloadTask.response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                throw DownloadError.invalidResponse
            }
            let attributes = try FileManager.default.attributesOfItem(atPath: location.path)
            let fileSize = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            if fileSize <= 0 || (expectedSize > 0 && fileSize != expectedSize) {
                throw DownloadError.invalidSize
            }
            let folder = destination.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: destination.path) {
                try FileManager.default.removeItem(at: destination)
            }
            try FileManager.default.moveItem(at: location, to: destination)
            Self.cleanupOldFiles(in: folder, keeping: destination.lastPathComponent)
            finish(with: .success(destination))
            session.finishTasksAndInvalidate()
        } catch {
            finish(with: .failure(error))
            session.finishTasksAndInvalidate()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            let nsError = error as NSError
            let mapped: Error = nsError.domain == NSURLErrorDomain && nsError.code == NSURLErrorCancelled
                ? DownloadError.cancelled : error
            finish(with: .failure(mapped))
            session.finishTasksAndInvalidate()
        } else {
            finish(with: .failure(DownloadError.invalidResponse))
            session.finishTasksAndInvalidate()
        }
    }

    private func finish(with result: Result<URL, Error>) {
        lock.lock()
        guard !finished else { lock.unlock(); return }
        finished = true
        let callback = completion
        completion = nil
        task = nil
        session = nil
        lock.unlock()
        callback?(result)
    }

    private static func cleanupOldFiles(in directory: URL, keeping filename: String) {
        guard let entries = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else {
            return
        }
        for entry in entries where entry.lastPathComponent != filename {
            try? FileManager.default.removeItem(at: entry)
        }
    }
}

@MainActor
final class UpdateManager {
    private let checkInterval: TimeInterval = 3600
    private let canPresentPrompt: () -> Bool
    private var timer: Timer?
    private var initialCheckTask: Task<Void, Never>?
    private var checkTask: Task<Void, Never>?
    private var backgroundDownloader: DMGDownloader?
    private var lastETag: String?
    private var lastRelease: ReleaseUpdate?
    private var promptedVersion: String?
    private var pendingAutoPrompt: (release: ReleaseUpdate, dmgURL: URL?)?
    private var promptWindow: UpdatePromptWindow?

    init(canPresentPrompt: @escaping () -> Bool) {
        self.canPresentPrompt = canPresentPrompt
    }

    func refreshLocalization() {
        promptWindow?.refreshLocalization()
    }

    func startAutomaticChecks() {
        setAutomaticChecksEnabled(AppPreferences.autoDownloadUpdates)
        guard AppPreferences.autoDownloadUpdates else { return }
        initialCheckTask?.cancel()
        initialCheckTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            self?.checkForUpdates(manual: false)
        }
    }

    func setAutomaticChecksEnabled(_ enabled: Bool) {
        timer?.invalidate()
        timer = nil
        initialCheckTask?.cancel()
        initialCheckTask = nil
        guard enabled else {
            backgroundDownloader?.cancel()
            backgroundDownloader = nil
            pendingAutoPrompt = nil
            return
        }
        let repeating = Timer.scheduledTimer(withTimeInterval: checkInterval, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkForUpdates(manual: false)
            }
        }
        repeating.tolerance = 60
        timer = repeating
    }

    func checkForUpdates(manual: Bool) {
        if let promptWindow, promptWindow.window?.isVisible == true, manual {
            NSApp.activate(ignoringOtherApps: true)
            promptWindow.showWindow(nil)
            return
        }
        if checkTask != nil {
            guard manual else { return }
            checkTask?.cancel()
            checkTask = nil
        }

        checkTask = Task { [weak self] in
            guard let self else { return }
            defer { self.checkTask = nil }
            do {
                let outcome = try await self.fetchLatestRelease(useETag: !manual)
                guard !Task.isCancelled else { return }
                switch outcome {
                case .noReleases:
                    if manual {
                        self.showInfoAlert(title: L10n.text("update.upToDate"),
                                           message: L10n.text("update.noRelease", AppInfo.displayVersion()))
                    }
                case .upToDate:
                    if manual {
                        self.showInfoAlert(title: L10n.text("update.upToDate"),
                                           message: L10n.text("update.latest", AppInfo.displayVersion()))
                    }
                case .available(let release):
                    if manual {
                        let cached = self.verifiedCachedDMG(for: release.asset)
                        self.presentPrompt(release: release, downloadedDMG: cached, allowSkip: false)
                    } else {
                        await self.handleAutomaticUpdate(release)
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                if manual {
                    self.showFailureAlert(message: error.localizedDescription)
                }
            }
        }
    }

    func presentPendingPromptIfReady() {
        guard let pending = pendingAutoPrompt, canPresentPrompt() else { return }
        pendingAutoPrompt = nil
        presentPrompt(release: pending.release, downloadedDMG: pending.dmgURL, allowSkip: true)
    }

    private func handleAutomaticUpdate(_ release: ReleaseUpdate) async {
        guard AppPreferences.skippedVersion != release.version, promptedVersion != release.version else { return }
        var localDMG = verifiedCachedDMG(for: release.asset)
        if localDMG == nil, let asset = release.asset {
            localDMG = try? await downloadDMGInBackground(asset: asset)
            guard localDMG != nil, !Task.isCancelled else { return }
        }
        promptedVersion = release.version
        if canPresentPrompt() {
            presentPrompt(release: release, downloadedDMG: localDMG, allowSkip: true)
        } else {
            pendingAutoPrompt = (release, localDMG)
        }
    }

    private func fetchLatestRelease(useETag: Bool) async throws -> UpdateCheckOutcome {
        var request = URLRequest(url: AppInfo.latestReleaseAPIURL)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.timeoutInterval = 15
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("YCapture/\(AppInfo.version)", forHTTPHeaderField: "User-Agent")
        if useETag, let lastETag {
            request.setValue(lastETag, forHTTPHeaderField: "If-None-Match")
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw DownloadError.invalidResponse
        }
        switch http.statusCode {
        case 304:
            guard let cached = lastRelease else { return .upToDate }
            return AppVersion(cached.version) > AppVersion(AppInfo.version) ? .available(cached) : .upToDate
        case 404:
            return .noReleases
        case 200:
            let decoded = try JSONDecoder().decode(GitHubReleaseResponse.self, from: data)
            guard !decoded.draft, !decoded.prerelease else { return .noReleases }
            let release = decoded.toReleaseUpdate()
            lastETag = http.value(forHTTPHeaderField: "ETag")
            lastRelease = release
            return AppVersion(release.version) > AppVersion(AppInfo.version) ? .available(release) : .upToDate
        default:
            throw NSError(domain: "YCapture.Update", code: http.statusCode,
                          userInfo: [NSLocalizedDescriptionKey: L10n.text("update.error.http", http.statusCode)])
        }
    }

    private func cacheDirectory() -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("YCapture/Updates", isDirectory: true)
    }

    private func cachedDMGURL(for asset: ReleaseAsset) -> URL {
        let filename = URL(fileURLWithPath: asset.name).lastPathComponent
        return cacheDirectory().appendingPathComponent(filename, isDirectory: false)
    }

    private func verifiedCachedDMG(for asset: ReleaseAsset?) -> URL? {
        guard let asset else { return nil }
        let file = cachedDMGURL(for: asset)
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
              let size = (attributes[.size] as? NSNumber)?.int64Value,
              size > 0, (asset.size <= 0 || size == asset.size) else {
            return nil
        }
        return file
    }

    private func downloadDMGInBackground(asset: ReleaseAsset) async throws -> URL {
        let destination = cachedDMGURL(for: asset)
        backgroundDownloader?.cancel()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let downloader = DMGDownloader(destination: destination, expectedSize: asset.size,
                                               onProgress: { _, _ in }) { [weak self] result in
                    Task { @MainActor [weak self] in
                        self?.backgroundDownloader = nil
                        continuation.resume(with: result)
                    }
                }
                backgroundDownloader = downloader
                downloader.start(from: asset.downloadURL)
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.backgroundDownloader?.cancel()
                self?.backgroundDownloader = nil
            }
        }
    }

    private func presentPrompt(release: ReleaseUpdate, downloadedDMG: URL?, allowSkip: Bool) {
        promptWindow?.close()
        let controller = UpdatePromptWindow(
            release: release,
            downloadedDMG: downloadedDMG,
            allowSkip: allowSkip,
            cacheDestination: { [weak self] asset in self?.cachedDMGURL(for: asset) },
            onDismiss: { [weak self] in self?.promptWindow = nil }
        )
        promptWindow = controller
        NSApp.activate(ignoringOtherApps: true)
        controller.showWindow(nil)
    }

    private func showInfoAlert(title: String, message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L10n.text("common.ok"))
        alert.runModal()
    }

    private func showFailureAlert(message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L10n.text("update.checkFailed")
        alert.informativeText = message
        alert.addButton(withTitle: L10n.text("common.ok"))
        alert.addButton(withTitle: L10n.text("update.openRelease"))
        if alert.runModal() == .alertSecondButtonReturn {
            NSWorkspace.shared.open(AppInfo.releasesURL)
        }
    }
}

@MainActor
private final class UpdatePromptModel: ObservableObject {
    let release: ReleaseUpdate
    let allowSkip: Bool
    @Published var downloadedDMG: URL?
    @Published var isDownloading = false
    @Published var bytesWritten: Int64 = 0
    @Published var totalBytes: Int64 = 0
    @Published var errorMessage: String?

    init(release: ReleaseUpdate, downloadedDMG: URL?, allowSkip: Bool) {
        self.release = release
        self.downloadedDMG = downloadedDMG
        self.allowSkip = allowSkip
    }
}

@MainActor
private final class UpdatePromptWindow: NSWindowController, NSWindowDelegate {
    private let model: UpdatePromptModel
    private let cacheDestination: (ReleaseAsset) -> URL?
    private let onDismiss: () -> Void
    private var downloader: DMGDownloader?

    init(release: ReleaseUpdate, downloadedDMG: URL?, allowSkip: Bool,
         cacheDestination: @escaping (ReleaseAsset) -> URL?,
         onDismiss: @escaping () -> Void) {
        self.model = UpdatePromptModel(release: release, downloadedDMG: downloadedDMG, allowSkip: allowSkip)
        self.cacheDestination = cacheDestination
        self.onDismiss = onDismiss

        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 470, height: 380),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = L10n.text("update.title")
        window.isReleasedWhenClosed = false
        super.init(window: window)
        let view = UpdatePromptView(
            model: model,
            onPrimaryAction: { [weak self] in self?.handlePrimaryAction() },
            onOpenReleasePage: { [weak self] in self?.openReleasePage() },
            onSkipVersion: { [weak self] in self?.skipVersion() },
            onClose: { [weak self] in self?.close() }
        )
        window.contentViewController = NSHostingController(rootView: view)
        window.delegate = self
    }

    required init?(coder: NSCoder) { nil }

    func refreshLocalization() {
        window?.title = L10n.text("update.title")
        model.objectWillChange.send()
    }

    override func showWindow(_ sender: Any?) {
        let wasVisible = window?.isVisible == true
        if !wasVisible { window?.centerOnActiveScreen() }
        super.showWindow(sender)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        downloader?.cancel()
        downloader = nil
        onDismiss()
    }

    private func handlePrimaryAction() {
        if let dmgURL = model.downloadedDMG {
            NSWorkspace.shared.open(dmgURL)
            close()
            return
        }
        guard let asset = model.release.asset, let destination = cacheDestination(asset) else {
            openReleasePage()
            return
        }
        guard !model.isDownloading else { return }
        model.errorMessage = nil
        model.isDownloading = true
        model.bytesWritten = 0
        model.totalBytes = asset.size

        let task = DMGDownloader(destination: destination, expectedSize: asset.size) { [weak model] written, total in
            Task { @MainActor in
                model?.bytesWritten = written
                if total > 0 { model?.totalBytes = total }
            }
        } completion: { [weak self] result in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.downloader = nil
                self.model.isDownloading = false
                switch result {
                case .success(let url):
                    self.model.downloadedDMG = url
                    NSWorkspace.shared.open(url)
                    self.close()
                case .failure(let error):
                    if case DownloadError.cancelled = error { return }
                    self.model.errorMessage = error.localizedDescription
                }
            }
        }
        downloader = task
        task.start(from: asset.downloadURL)
    }

    private func openReleasePage() {
        NSWorkspace.shared.open(model.release.pageURL)
        close()
    }

    private func skipVersion() {
        AppPreferences.skippedVersion = model.release.version
        close()
    }
}

private struct UpdatePromptView: View {
    @ObservedObject var model: UpdatePromptModel
    let onPrimaryAction: () -> Void
    let onOpenReleasePage: () -> Void
    let onSkipVersion: () -> Void
    let onClose: () -> Void

    private var primaryTitle: String {
        if model.downloadedDMG != nil { return L10n.text("update.install") }
        if model.isDownloading { return L10n.text("update.downloading") }
        return model.release.asset != nil ? L10n.text("update.downloadAndInstall") : L10n.text("update.getDownload")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: AppInfo.logo)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 52, height: 52)
                    .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.text("update.available", AppInfo.name, AppInfo.displayVersion(model.release.version)))
                        .font(.headline)
                    HStack(spacing: 8) {
                        Text(L10n.text("update.versions", AppInfo.displayVersion(), AppInfo.displayVersion(model.release.version)))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if model.downloadedDMG != nil {
                            Text(L10n.text("update.ready"))
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .foregroundStyle(Color.green)
                                .background(Color.green.opacity(0.14), in: Capsule())
                        }
                    }
                }
                Spacer()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.text("update.notes"))
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)

                ScrollView {
                    ReleaseNotesView(markdown: model.release.notes)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.primary.opacity(0.045), in: RoundedRectangle(cornerRadius: 8))
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .stroke(Color.primary.opacity(0.08), lineWidth: 0.5)
                )
            }

            if model.isDownloading {
                VStack(alignment: .leading, spacing: 4) {
                    if model.totalBytes > 0 {
                        ProgressView(value: Double(model.bytesWritten), total: Double(model.totalBytes))
                        Text(downloadStatusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    } else {
                        ProgressView()
                            .controlSize(.small)
                        Text(L10n.text("update.downloadingInstaller"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } else if let errorMessage = model.errorMessage {
                Text(errorMessage)
                    .font(.caption)
                    .foregroundStyle(.red)
            } else if model.downloadedDMG != nil {
                Text(L10n.text("update.install.help"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            HStack {
                if model.allowSkip && !model.isDownloading {
                    Button(L10n.text("update.skip"), action: onSkipVersion)
                }
                Button(L10n.text("update.releasePage"), action: onOpenReleasePage)
                Spacer()
                Button(model.isDownloading ? L10n.text("common.cancel") : L10n.text("update.later"), role: .cancel, action: onClose)
                Button(primaryTitle, action: onPrimaryAction)
                    .buttonStyle(.borderedProminent)
                    .disabled(model.isDownloading)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 470, height: 380)
        .background(Color(nsColor: .windowBackgroundColor))
        .tint(Color(nsColor: .yuCapAccent))
    }

    private var downloadStatusText: String {
        let written = ByteCountFormatter.string(fromByteCount: model.bytesWritten, countStyle: .file)
        let total = ByteCountFormatter.string(fromByteCount: model.totalBytes, countStyle: .file)
        let percent = model.totalBytes > 0 ? Int((Double(model.bytesWritten) / Double(model.totalBytes) * 100).rounded()) : 0
        return L10n.text("update.progress", written, total, percent)
    }
}

private struct ReleaseNotesView: View {
    let markdown: String

    private enum LineBlock: Identifiable {
        case heading(Int, String)
        case bullet(String)
        case paragraph(String)

        var id: String {
            switch self {
            case .heading(let level, let text): "h\(level)-\(text)"
            case .bullet(let text): "b-\(text)"
            case .paragraph(let text): "p-\(text)"
            }
        }
    }

    private var blocks: [LineBlock] {
        let lines = markdown.components(separatedBy: .newlines)
        var result: [LineBlock] = []
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("### ") {
                result.append(.heading(3, String(line.dropFirst(4))))
            } else if line.hasPrefix("## ") {
                result.append(.heading(2, String(line.dropFirst(3))))
            } else if line.hasPrefix("# ") {
                result.append(.heading(1, String(line.dropFirst(2))))
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") {
                result.append(.bullet(String(line.dropFirst(2))))
            } else {
                result.append(.paragraph(line))
            }
        }
        return result
    }

    var body: some View {
        if blocks.isEmpty {
            Text(L10n.text("update.noNotes"))
                .font(.callout)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                    switch block {
                    case .heading(let level, let text):
                        inlineText(text)
                            .font(level <= 2 ? .subheadline.weight(.semibold) : .callout.weight(.semibold))
                            .padding(.top, index == 0 ? 0 : 4)
                    case .bullet(let text):
                        HStack(alignment: .top, spacing: 6) {
                            Text("•")
                                .foregroundStyle(.secondary)
                            inlineText(text)
                                .font(.callout)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    case .paragraph(let text):
                        inlineText(text)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    private func inlineText(_ content: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: content,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attributed)
        }
        return Text(content)
    }
}
