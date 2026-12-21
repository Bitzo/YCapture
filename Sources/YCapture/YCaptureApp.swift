import AppKit
import Carbon.HIToolbox
import ScreenCaptureKit

@MainActor final class YCaptureApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let history = ScreenshotHistory.shared
    private var item: NSStatusItem!
    private var selection: CaptureWindow?
    private var starting = false
    private var editors: [ScreenshotEditor] = []
    private var pins: [PinnedScreenshot] = []
    private var hotkeys: [ShortcutAction: EventHotKeyRef] = [:]
    private var shortcutItems: [ShortcutAction: NSMenuItem] = [:]
    private var settingsWindow: SettingsWindow?
    private var handler: EventHandlerRef?
    private lazy var updater = UpdateManager { [weak self] in self?.captureIdle ?? false }
    private var captureIdle: Bool { !starting && selection == nil && editors.isEmpty }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = AppInfo.menuIcon
        installStatusMenu()
        item.isVisible = AppPreferences.showMenuBarIcon
        installEditMenu()
        installHotkeys()
        history.start()
        updater.startAutomaticChecks()
    }

    private func installStatusMenu() {
        let menu = NSMenu()
        let capture = menu.addItem(withTitle: L10n.text("capture.title"), action: #selector(regionCapture), keyEquivalent: "")
        capture.target = self
        shortcutItems[.capture] = capture
        let historyItem = menu.addItem(withTitle: L10n.text("app.history"), action: #selector(showHistory), keyEquivalent: "")
        historyItem.target = self
        shortcutItems[.history] = historyItem
        let settings = menu.addItem(withTitle: L10n.text("common.settings.ellipsis"), action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(.separator())
        let support = menu.addItem(withTitle: L10n.text("app.support"), action: #selector(openSupport), keyEquivalent: "")
        support.target = self
        let version = menu.addItem(withTitle: AppInfo.versionLabel, action: #selector(openReleases), keyEquivalent: "")
        version.target = self
        let checkUpdates = menu.addItem(withTitle: L10n.text("update.check"), action: #selector(checkForUpdates), keyEquivalent: "")
        checkUpdates.target = self
        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.text("app.quit", AppInfo.name), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        for action in ShortcutAction.allCases where hotkeys[action] != nil {
            updateShortcutMenuItem(action, action.shortcut)
        }
    }

    private func refreshLocalization() {
        installStatusMenu()
        installEditMenu()
        refreshStatusTooltip()
        settingsWindow?.refreshLocalization()
        history.refreshLocalization()
        updater.refreshLocalization()
        for pin in pins { pin.refreshLocalization() }
        for editor in editors { editor.refreshLocalization() }
        selection?.contentView?.needsDisplay = true
    }

    private func installEditMenu() {
        let mainMenu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        let settings = appMenu.addItem(withTitle: L10n.text("common.settings.ellipsis"), action: #selector(showSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.text("app.quit", AppInfo.name), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: L10n.text("app.edit"))
        for (title, action, key) in [(L10n.text("common.cut"), "cut:", "x"), (L10n.text("common.copy"), "copy:", "c"),
                                     (L10n.text("common.paste"), "paste:", "v"), (L10n.text("common.selectAll"), "selectAll:", "a")] {
            editMenu.addItem(withTitle: title, action: NSSelectorFromString(action), keyEquivalent: key)
        }
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)
        NSApp.mainMenu = mainMenu
    }

    private func installHotkeys() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var id = EventHotKeyID()
            let result = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                           nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
            guard result == noErr, id.signature == 0x59554350, let action = ShortcutAction(rawValue: id.id) else { return OSStatus(eventNotHandledErr) }
            let delegate = Unmanaged<YCaptureApp>.fromOpaque(context).takeUnretainedValue()
            Task { @MainActor in
                if delegate.settingsWindow?.handleRecordedHotkey(action) == true { return }
                switch action {
                case .capture: delegate.beginCapture()
                case .history:
                    if delegate.captureIdle { delegate.showHistory() }
                }
            }
            return noErr
        }, 1, &type, Unmanaged.passUnretained(self).toOpaque(), &handler)
        if status == noErr {
            for action in ShortcutAction.allCases {
                if let value = action.shortcut { _ = registerShortcut(action, value) }
            }
        }
        refreshStatusTooltip()
    }

    private func refreshStatusTooltip() {
        if handler == nil {
            item.button?.toolTip = L10n.text("shortcut.registerAllFailed", AppInfo.name)
        } else if let unregistered = ShortcutAction.allCases.last(where: { $0.shortcut != nil && hotkeys[$0] == nil }),
                  let shortcut = unregistered.shortcut {
            item.button?.toolTip = L10n.text("shortcut.registerFailed", AppInfo.name, shortcut.title)
        } else {
            item.button?.toolTip = AppInfo.name
        }
    }

    private func registerShortcut(_ action: ShortcutAction, _ value: CaptureShortcut?) -> Bool {
        if let value {
            guard handler != nil else { return false }
            var reference: EventHotKeyRef?
            let id = EventHotKeyID(signature: 0x59554350, id: action.rawValue)
            let status = RegisterEventHotKey(value.keyCode, value.modifiers, id, GetApplicationEventTarget(), 0, &reference)
            guard status == noErr, let reference else { return false }
            if let old = hotkeys[action] { UnregisterEventHotKey(old) }
            hotkeys[action] = reference
        } else if let old = hotkeys.removeValue(forKey: action) {
            UnregisterEventHotKey(old)
        }
        updateShortcutMenuItem(action, value)
        return true
    }

    private func updateShortcutMenuItem(_ action: ShortcutAction, _ value: CaptureShortcut?) {
        shortcutItems[action]?.keyEquivalent = value?.key ?? ""
        shortcutItems[action]?.keyEquivalentModifierMask = value?.menuModifiers ?? []
    }

    private func updateShortcut(_ action: ShortcutAction, _ value: CaptureShortcut?) -> Bool {
        if action == .capture && value == nil { return false }
        if let value, let current = action.shortcut, current.keyCode == value.keyCode,
           current.modifiers == value.modifiers, hotkeys[action] != nil { return true }
        guard registerShortcut(action, value) else { return false }
        switch action {
        case .capture:
            if let value { AppPreferences.shortcut = value }
        case .history: AppPreferences.historyShortcut = value
        }
        refreshStatusTooltip()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        history.flush()
        for hotkey in hotkeys.values { UnregisterEventHotKey(hotkey) }
        if let handler { RemoveEventHandler(handler) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !AppPreferences.showMenuBarIcon else { return true }
        showSettings()
        return false
    }

    @objc private func showHistory() {
        settingsWindow?.stopKeyboardCapture()
        history.showWindow()
    }

    @objc private func showSettings() {
        let controller = settingsWindow ?? SettingsWindow(
            updateShortcut: { [weak self] in self?.updateShortcut($0, $1) ?? false },
            onMenuBarIconChange: { [weak self] in self?.item.isVisible = $0 },
            onAutoUpdateChange: { [weak self] in self?.updater.setAutomaticChecksEnabled($0) },
            onLanguageChange: { [weak self] in self?.refreshLocalization() }
        )
        settingsWindow = controller
        NSApp.activate(ignoringOtherApps: true)
        controller.showWindow(nil)
    }

    @objc private func openSupport() {
        NSWorkspace.shared.open(AppInfo.repositoryURL)
    }

    @objc private func openReleases() {
        NSWorkspace.shared.open(AppInfo.releasesURL)
    }

    @objc private func checkForUpdates() {
        updater.checkForUpdates(manual: true)
    }

    @objc private func regionCapture() {
        settingsWindow?.stopKeyboardCapture()
        beginCapture()
    }

    private func beginCapture() {
        guard !starting, selection == nil,
              !editors.contains(where: { $0.window is CaptureWindow }) else {
            NSSound.beep()
            return
        }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            showError(L10n.text("capture.permission.required"), L10n.text("capture.permission.help"))
            return
        }

        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let notchPanel = history.prepareForSnapshot(on: screen)
        starting = true
        let visiblePins = pins.filter(\.isVisible)
        var includedWindows: [NSWindow] = visiblePins
        if let notchPanel { includedWindows.append(notchPanel) }
        let notchID = notchPanel.flatMap { CGWindowID(exactly: $0.windowNumber) }
        if let settings = settingsWindow?.window, settings.isVisible {
            includedWindows.append(settings)
            if let sheet = settings.attachedSheet, sheet.isVisible { includedWindows.append(sheet) }
        }
        let includedOwnWindowIDs = Set(includedWindows.compactMap { CGWindowID(exactly: $0.windowNumber) })
        for pin in visiblePins { pin.setCaptureInProgress(true) }
        Task {
            defer {
                starting = false
                refreshHistoryVisibility()
                for pin in visiblePins { pin.setCaptureInProgress(false) }
            }
            do {
                let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
                guard let source = CaptureSource(screen: screen, content: content, includedOwnWindowIDs: includedOwnWindowIDs) else {
                    showError(L10n.text("capture.display.missing"), L10n.text("capture.display.retry"))
                    return
                }
                let windowTargets = source.windowTargets(in: content, notchID: notchID)
                let image = try await source.image()
                showSelection(image: image, source: source, windowTargets: windowTargets)
            } catch {
                showError(L10n.text("capture.failed"), error.localizedDescription)
            }
        }
    }

    private func showSelection(image: CGImage, source: CaptureSource, windowTargets: [WindowCaptureTarget]) {
        let screen = source.screen
        let window = CaptureWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.setFrame(screen.frame, display: false)
        window.level = .screenSaver
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.acceptsMouseMovedEvents = true
        let desktopApp = NSWorkspace.shared.frontmostApplication
        let view = SelectionView(frame: CGRect(origin: .zero, size: screen.frame.size),
                                 image: image, windowTargets: windowTargets) { [weak self, weak window] result in
            guard let self, let window, self.selection === window else { return }
            switch result {
            case .region(let rect):
                guard !self.starting else { return }
                self.selection = nil
                let overlay = CaptureOverlay(window: window, region: rect, source: source, desktopApp: desktopApp)
                self.openEditor(image: image, screen: screen, overlay: overlay)
            case .window(let target):
                guard !self.starting else { return }
                self.captureWindow(target, on: screen, in: window, desktopSnapshot: image)
            case nil:
                self.selection = nil
                window.orderOut(nil)
                self.refreshHistoryVisibility()
                desktopApp?.activate()
                self.updater.presentPendingPromptIfReady()
            }
        }
        selection = window
        window.contentView = view
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(view)
    }

    private func captureWindow(_ target: WindowCaptureTarget, on screen: NSScreen, in window: CaptureWindow,
                               desktopSnapshot: CGImage) {
        starting = true
        let shadow = AppPreferences.windowShadow
        Task {
            defer {
                starting = false
                refreshHistoryVisibility()
                updater.presentPendingPromptIfReady()
            }
            do {
                let capture = try await target.image(shadow: shadow, desktop: desktopSnapshot, screenSize: screen.frame.size)
                guard selection === window else { return }
                selection = nil
                let overlay = CaptureOverlay(window: window, region: target.region, desktopSnapshot: desktopSnapshot,
                                             imageRegion: capture.region)
                openEditor(image: capture.image, screen: screen, overlay: overlay)
            } catch {
                guard selection === window else { return }
                selection = nil
                window.orderOut(nil)
                showError(L10n.text("capture.window.failed"), error.localizedDescription)
            }
        }
    }

    private func openEditor(image: CGImage, screen: NSScreen, overlay: CaptureOverlay? = nil,
                            editingPin: PinnedScreenshot? = nil) {
        let editor = ScreenshotEditor(image: image, screen: screen, overlay: overlay,
                                      pinnedDocument: editingPin?.document) { [weak self, weak editingPin] snapshot in
            if let editingPin { editingPin.replace(with: snapshot) }
            else { self?.pin(snapshot, on: screen) }
        }
        if let editingPin {
            editor.onClose = { [weak editingPin] in editingPin?.orderFrontRegardless() }
        }
        history.beginEditing()
        editor.onOutput = { [weak self] data, date in
            self?.history.receive(data, date: date, screen: screen)
        }
        editor.window?.delegate = self
        editors.append(editor)
        NSApp.activate(ignoringOtherApps: true)
        editor.showWindow(nil)
    }

    private func pin(_ snapshot: PinSnapshot, on screen: NSScreen) {
        let available = screen.visibleFrame
        let scale = min(1 / snapshot.document.backingScale,
                        available.width / CGFloat(snapshot.preview.width),
                        available.height / CGFloat(snapshot.preview.height))
        let size = CGSize(width: CGFloat(snapshot.preview.width) * scale, height: CGFloat(snapshot.preview.height) * scale)
        let topLeft = CGPoint(x: available.minX, y: available.maxY)
        let x = max(available.minX, min(topLeft.x, available.maxX - size.width))
        let y = max(available.minY, min(topLeft.y - size.height, available.maxY - size.height))
        let fallback = CGRect(origin: CGPoint(x: x, y: y), size: size)
        let window = PinnedScreenshot(snapshot: snapshot, frame: snapshot.screenFrame ?? fallback)
        window.delegate = self
        window.onEdit = { [weak self, weak window] in
            if let window { self?.editPin(window) }
        }
        pins.append(window)
        window.orderFrontRegardless()
    }

    private func editPin(_ pin: PinnedScreenshot) {
        guard !starting, selection == nil,
              !editors.contains(where: { $0.window is CaptureWindow }),
              let screen = pin.screen ?? NSScreen.main else { return }
        let frame = pin.imageFrame
        let window = CaptureWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.setFrame(screen.frame, display: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        let rect = CGRect(x: frame.minX - screen.frame.minX, y: screen.frame.maxY - frame.maxY,
                          width: frame.width, height: frame.height)
        pin.orderOut(nil)
        openEditor(image: pin.document.image, screen: screen, overlay: CaptureOverlay(window: window, region: rect),
                   editingPin: pin)
    }

    private func refreshHistoryVisibility() {
        history.setCapturing(starting || selection != nil || !editors.isEmpty)
    }

    func windowWillClose(_ notification: Notification) {
        guard let closed = notification.object as? NSWindow else { return }
        let onClose = editors.first { $0.window === closed }?.onClose
        editors.removeAll { $0.window === closed }
        pins.removeAll { $0 === closed }
        refreshHistoryVisibility()
        onClose?()
        updater.presentPendingPromptIfReady()
    }

    private func showError(_ title: String, _ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: L10n.text("common.ok"))
        alert.runModal()
    }
}

@main struct YCaptureMain {
    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = YCaptureApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}
