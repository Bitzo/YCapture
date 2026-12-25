import AppKit
import SwiftUI
import ImageIO
import QuickLook

enum PreviewCorner: String, CaseIterable {
    // Keep the raw values so previously saved preview positions still load.
    case topLeft = "左上角", topRight = "右上角", bottomLeft = "左下角", bottomRight = "右下角"

    var label: String {
        switch self {
        case .topLeft: L10n.text("preview.corner.topLeft")
        case .topRight: L10n.text("preview.corner.topRight")
        case .bottomLeft: L10n.text("preview.corner.bottomLeft")
        case .bottomRight: L10n.text("preview.corner.bottomRight")
        }
    }
}

@MainActor
final class ScreenshotHistory: ObservableObject {
    static let shared = ScreenshotHistory()
    private let defaults = UserDefaults.standard
    @Published var previewEnabled: Bool {
        didSet {
            defaults.set(previewEnabled, forKey: "previewEnabled")
            if !previewEnabled { dismissPreview() }
        }
    }
    @Published var corner: PreviewCorner {
        didSet { defaults.set(corner.rawValue, forKey: "previewCorner") }
    }
    @Published var seconds: Int {
        didSet { defaults.set(seconds, forKey: "previewSeconds") }
    }
    @Published var enabled: Bool {
        didSet { defaults.set(enabled, forKey: "historyEnabled") }
    }
    @Published var limit: Int {
        didSet {
            defaults.set(limit, forKey: "historyLimit")
            update()
        }
    }
    @Published var retention: HistoryRetention {
        didSet {
            defaults.set(["enabled": retention.enabled, "amount": retention.amount,
                          "unit": retention.unit.rawValue], forKey: "historyRetention")
            update()
        }
    }
    @Published var notch: Bool {
        didSet {
            defaults.set(notch, forKey: "historyNotch")
            configureNotch()
        }
    }
    @Published var hover: Bool {
        didSet {
            defaults.set(hover, forKey: "historyHover")
            configureNotch()
        }
    }

    private init() {
        defaults.register(defaults: ["previewEnabled": true, "previewSeconds": 8, "historyEnabled": true,
                                     "historyLimit": 30, "historyHover": true])
        previewEnabled = defaults.bool(forKey: "previewEnabled")
        corner = PreviewCorner(rawValue: defaults.string(forKey: "previewCorner") ?? "") ?? .bottomRight
        seconds = min(30, max(1, defaults.integer(forKey: "previewSeconds")))
        enabled = defaults.bool(forKey: "historyEnabled")
        limit = min(200, max(1, defaults.integer(forKey: "historyLimit")))
        if let saved = defaults.dictionary(forKey: "historyRetention"),
           let enabled = saved["enabled"] as? Bool, let amount = saved["amount"] as? Int, amount > 0,
           let name = saved["unit"] as? String, let unit = HistoryRetention.Unit(rawValue: name) {
            retention = HistoryRetention(enabled: enabled, amount: amount, unit: unit)
        } else {
            retention = HistoryRetention()
        }
        notch = defaults.bool(forKey: "historyNotch")
        hover = defaults.bool(forKey: "historyHover")
    }

    @Published private(set) var entries: [HistoryEntry] = []
    @Published private(set) var failure: String?
    private let queue = DispatchQueue(label: "YCapture.history")
    private let store = HistoryStore(directory: URL.cachesDirectory.appending(path: "com.yucap.local/History"))
    private var window: NSWindow?
    private var original: OriginalScreenshotWindow?
    private var preview: ScreenshotPreview?
    private var previewTask: Task<Void, Never>?
    private var shelf: NotchShelf?
    private var capturing = false
    private var expirationTimer: Timer?

    func start() {
        update()
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(checkExpiration),
            name: NSWorkspace.didWakeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(checkExpiration),
            name: .NSSystemClockDidChange, object: nil)
        configureNotch()
        NotificationCenter.default.addObserver(self, selector: #selector(configureNotch),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    @objc private func checkExpiration() {
        if retention.enabled { update() }
    }

    private func scheduleExpiration() {
        expirationTimer?.invalidate()
        expirationTimer = nil
        guard retention.enabled else { return }
        let deadline: Date
        if failure != nil {
            deadline = Date().addingTimeInterval(60)
        } else if let oldest = entries.last, let expiration = retention.expiration(of: oldest) {
            deadline = expiration
        } else { return }
        let timer = Timer(fire: deadline, interval: 0, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkExpiration() }
        }
        RunLoop.main.add(timer, forMode: .common)
        expirationTimer = timer
    }

    func flush() { queue.sync {} }

    func update(_ change: @escaping (HistoryStore) throws -> Void = { _ in }) {
        let count = min(200, max(1, limit))
        queue.async { [store, retention] in
            do {
                try change(store)
                let items = try store.entries(limit: count, retention: retention)
                DispatchQueue.main.async {
                    self.entries = items
                    self.failure = nil
                    self.scheduleExpiration()
                }
            } catch {
                DispatchQueue.main.async {
                    self.failure = error.localizedDescription
                    self.scheduleExpiration()
                }
            }
        }
    }

    func prepareForSnapshot(on screen: NSScreen) -> NSWindow? {
        capturing = true
        dismissPreview()
        guard let panel = shelf?.prepareForSnapshot(), panel.screen == screen else {
            configureNotch()
            return nil
        }
        return panel
    }

    func beginEditing() {
        capturing = true
        dismissPreview()
        configureNotch()
    }

    func setCapturing(_ value: Bool) {
        guard value != capturing else { return }
        capturing = value
        if value { dismissPreview() }
        configureNotch()
    }

    @objc func configureNotch() {
        shelf?.close()
        shelf = nil
        guard notch, !capturing, let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) else { return }
        shelf = NotchShelf(screen: screen, history: self)
    }

    func dismissPreview() {
        previewTask?.cancel()
        previewTask = nil
        preview?.close()
        preview = nil
    }

    func receive(_ png: Data, date: Date, screen: NSScreen) {
        if enabled { update { try $0.insert(png) } }
        dismissPreview()
        guard previewEnabled else { return }
        previewTask = Task {
            let image = await Task.detached(priority: .userInitiated) { thumbnail(png) }.value
            guard !Task.isCancelled, let image else { return }
            preview = ScreenshotPreview(image: image, png: png, date: date, screen: screen, history: self)
        }
    }

    func showOriginal(_ image: NSImage, on screen: NSScreen?) {
        guard let screen = screen ?? NSScreen.main else { return }
        dismissPreview()
        original?.close()
        let window = OriginalScreenshotWindow(image: image, screen: screen)
        original = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func showWindow() {
        shelf?.collapse()
        if window == nil {
            let panel = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 440),
                                 styleMask: [.titled, .closable, .miniaturizable, .resizable],
                                 backing: .buffered, defer: false)
            panel.title = L10n.text("history.title")
            panel.isReleasedWhenClosed = false
            panel.contentView = NSHostingView(rootView: HistoryView(history: self))
            panel.minSize = NSSize(width: 370, height: 260)
            window = panel
        }
        if window?.isVisible != true { window?.centerOnActiveScreen() }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func refreshLocalization() {
        window?.title = L10n.text("history.title")
        original?.title = L10n.text("preview.title")
        objectWillChange.send()
    }
}

func thumbnail(_ data: Data) -> CGImage? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
    return CGImageSourceCreateThumbnailAtIndex(source, 0, [
        kCGImageSourceCreateThumbnailFromImageAlways: true,
        kCGImageSourceThumbnailMaxPixelSize: 420,
        kCGImageSourceShouldCacheImmediately: true
    ] as CFDictionary)
}

@MainActor
func saveScreenshot(_ png: Data, date: Date) {
    let folder = AppPreferences.saveFolder
    let template = AppPreferences.nameTemplate
    do {
        if AppPreferences.confirmSaveLocation {
            let panel = NSSavePanel()
            panel.allowedContentTypes = [.png]
            panel.directoryURL = folder
            panel.nameFieldStringValue = template.availablePNGName(for: date, in: folder)
            NSApp.activate(ignoringOtherApps: true)
            if panel.runModal() == .OK, let url = panel.url { try png.write(to: url, options: .atomic) }
        } else {
            try template.writePNG(png, for: date, in: folder)
        }
    } catch { NSApp.presentError(error) }
}

struct HistoryView: View {
    @ObservedObject var history: ScreenshotHistory
    var notchSize: CGSize?
    var dismiss: (() -> Void)?
    private final class Confirmation: ObservableObject {
        @Published var showing = false
    }
    @StateObject private var confirmation = Confirmation()

    var body: some View {
        VStack(spacing: 0) {
            if let notchSize {
                HStack(spacing: 0) {
                    HStack(spacing: 7) {
                        Image(systemName: "clock.arrow.circlepath")
                        Text(L10n.text("history.title")).fontWeight(.medium)
                        if !history.entries.isEmpty {
                            Text("\(history.entries.count)").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading)
                    Color.clear.frame(width: notchSize.width + 8)
                    HStack(spacing: 14) {
                        if !history.entries.isEmpty {
                            Button { confirmation.showing = true } label: { Image(systemName: "trash") }
                                .help(L10n.text("history.clear.help"))
                        }
                        Button { history.showWindow() } label: { Image(systemName: "macwindow") }
                            .help(L10n.text("history.openWindow"))
                        Button { dismiss?() } label: { Image(systemName: "xmark.circle.fill") }
                            .help(L10n.text("history.collapse"))
                    }.buttonStyle(.plain).frame(maxWidth: .infinity, alignment: .trailing)
                }
                .font(.system(size: 12)).foregroundStyle(.white)
                .padding(.horizontal, 20).frame(height: notchSize.height)
                if !history.enabled && !history.entries.isEmpty {
                    Text(L10n.text("history.paused")).foregroundStyle(.secondary).font(.caption)
                }
            } else {
                HStack {
                    Label(L10n.text("history.title"), systemImage: "clock.arrow.circlepath").font(.headline)
                    Text("\(history.entries.count)").foregroundStyle(.secondary).monospacedDigit()
                    Spacer()
                    if !history.enabled { Text(L10n.text("history.paused")).foregroundStyle(.secondary) }
                    Button(L10n.text("common.clear.ellipsis")) { confirmation.showing = true }.disabled(history.entries.isEmpty)
                }.padding(14)
                Divider()
            }
            if let failure = history.failure {
                Text(L10n.text("history.error", failure)).font(.caption).foregroundStyle(.orange).padding(6)
            }
            if history.entries.isEmpty {
                if notchSize != nil {
                    VStack(spacing: 7) {
                        Image(systemName: "photo.on.rectangle").font(.system(size: 23))
                            .foregroundStyle(.white.opacity(0.65))
                        Text(history.enabled ? L10n.text("history.empty") : L10n.text("history.paused")).font(.headline)
                        Text(history.enabled ? L10n.text("history.shelf.empty.help") : L10n.text("history.paused.help"))
                            .font(.caption).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity).padding(.bottom, 10)
                } else {
                    ContentUnavailableView(L10n.text("history.empty"), systemImage: "photo.on.rectangle",
                        description: Text(history.enabled ? L10n.text("history.window.empty.help") : L10n.text("history.paused.help")))
                }
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 145), spacing: 12)], spacing: 14) {
                        ForEach(history.entries) { entry in
                            HistoryCard(entry: entry) { history.update { try $0.remove(entry) } }
                        }
                    }.padding(14)
                }
            }
        }
        .alert(L10n.text("history.clear.confirm"), isPresented: $confirmation.showing) {
            Button(L10n.text("common.cancel"), role: .cancel) {}
            Button(L10n.text("common.clear"), role: .destructive) { history.update { _ = try $0.entries(limit: 0) } }
        } message: { Text(L10n.text("history.clear.helpDetail")) }
    }
}

private struct HistoryCard: View {
    let entry: HistoryEntry
    let remove: () -> Void
    private final class CardState: ObservableObject {
        @Published var image: CGImage?
        @Published var unavailable = false
        @Published var copied = false
        @Published var preview: URL?
    }
    @StateObject private var state = CardState()

    var body: some View {
        VStack(spacing: 6) {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(.secondary.opacity(0.12))
                if let image = state.image {
                    Image(decorative: image, scale: 2).resizable().scaledToFit().padding(4)
                } else if state.unavailable { Text(L10n.text("history.imageUnavailable")) }
                else { ProgressView().controlSize(.small) }
            }
            .frame(height: 104).contentShape(Rectangle())
            .onTapGesture { copy() }
            .onDrag { NSItemProvider(contentsOf: entry.id) ?? NSItemProvider() }
            .help(L10n.text("history.card.help"))
            HStack {
                Text(state.copied ? L10n.text("history.copied") : entry.date.formatted(.dateTime.month().day().hour().minute().second().locale(L10n.locale)))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                Spacer()
                Menu { actions } label: { Image(systemName: "ellipsis.circle") }
                    .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }
        }
        .contextMenu { actions }
        .quickLookPreview($state.preview)
        .task(id: entry.id) {
            let url = entry.id
            let result = await Task.detached(priority: .utility) {
                (try? Data(contentsOf: url, options: .mappedIfSafe)).flatMap(thumbnail)
            }.value
            guard !Task.isCancelled else { return }
            state.image = result
            state.unavailable = result == nil
        }
        .task(id: state.copied) {
            if state.copied {
                try? await Task.sleep(for: .seconds(1.2))
                state.copied = false
            }
        }
    }

    @ViewBuilder private var actions: some View {
        Button(L10n.text("history.previewOriginal")) { state.preview = entry.id }
        Button(L10n.text("common.copy"), action: copy)
        Button(L10n.text("common.save.ellipsis")) { read { saveScreenshot($0, date: entry.date) } }
        ShareLink(item: entry.id) { Text(L10n.text("common.share")) }
        Divider()
        Button(L10n.text("common.delete"), role: .destructive, action: remove)
    }

    private func copy() {
        read {
            state.copied = copyPNGToClipboard($0)
            if !state.copied { NSSound.beep() }
        }
    }

    private func read(_ action: (Data) -> Void) {
        do { action(try Data(contentsOf: entry.id, options: .mappedIfSafe)) }
        catch { NSApp.presentError(error) }
    }
}
