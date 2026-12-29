import AppKit

@MainActor
final class ScreenshotPreview: NSImageView, NSDraggingSource, NSSharingServicePickerDelegate {
    private let panel: NSPanel
    private let png: Data
    private let date: Date
    private weak var history: ScreenshotHistory?
    private var timer: Timer?
    private var picker: NSSharingServicePicker?
    private var trackingMenu = false
    private var pressLocation: NSPoint?
    private var dragging = false
    private var dragDirectory: URL?

    init(image: CGImage, png: Data, date: Date, screen: NSScreen, history: ScreenshotHistory) {
        self.history = history
        self.png = png
        self.date = date
        let scale = min(196 / CGFloat(image.width), 132 / CGFloat(image.height))
        let size = CGSize(width: max(72, CGFloat(image.width) * scale) + 10,
                          height: max(54, CGFloat(image.height) * scale) + 10)
        let area = screen.visibleFrame.insetBy(dx: 18, dy: 18)
        let left = history.corner == .topLeft || history.corner == .bottomLeft
        let top = history.corner == .topLeft || history.corner == .topRight
        let rect = NSRect(x: left ? area.minX : area.maxX - size.width,
                          y: top ? area.maxY - size.height : area.minY, width: size.width, height: size.height)
        panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true
        layer?.backgroundColor = NSColor.white.cgColor
        layer?.cornerRadius = 9
        layer?.masksToBounds = true
        imageScaling = .scaleNone
        let imageSize = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        self.image = NSImage(cgImage: image, size: imageSize)
        layer?.borderWidth = 4
        layer?.borderColor = NSColor.white.cgColor
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.activeAlways, .mouseEnteredAndExited, .cursorUpdate],
                                      owner: self, userInfo: nil))
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.contentView = self
        panel.setFrame(rect, display: true)
        let animate = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if animate { panel.alphaValue = 0 }
        panel.orderFrontRegardless()
        if animate {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.15
                panel.animator().alphaValue = 1
            }
        }
        schedule()
    }

    required init?(coder: NSCoder) { nil }

    func close() {
        timer?.invalidate()
        panel.orderOut(nil)
        panel.contentView = nil
    }

    private func schedule() {
        timer?.invalidate()
        guard let history, picker == nil, !trackingMenu, !dragging, !panel.frame.contains(NSEvent.mouseLocation) else { return }
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(max(1, history.seconds)), repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.history?.dismissPreview() }
        }
    }

    override func cursorUpdate(with event: NSEvent) { NSCursor.pointingHand.set() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseEntered(with event: NSEvent) { timer?.invalidate() }
    override func mouseExited(with event: NSEvent) { schedule() }
    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            rightMouseDown(with: event)
            return
        }
        pressLocation = event.locationInWindow
    }

    override func mouseUp(with event: NSEvent) {
        defer { pressLocation = nil }
        guard pressLocation != nil, bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        previewShot()
    }

    override func rightMouseDown(with event: NSEvent) {
        pressLocation = nil
        timer?.invalidate()
        let menu = NSMenu()
        for (title, action) in [(L10n.text("common.preview"), #selector(previewShot)),
                                (L10n.text("common.copy"), #selector(copyShot)), (L10n.text("common.save"), #selector(saveShot)),
                                (L10n.text("common.share"), #selector(shareShot)), (L10n.text("common.close"), #selector(hideShot))] {
            if action == #selector(hideShot) { menu.addItem(.separator()) }
            menu.addItem(withTitle: title, action: action, keyEquivalent: "").target = self
        }
        trackingMenu = true
        NSMenu.popUpContextMenu(menu, with: event, for: self)
        trackingMenu = false
        if window != nil { schedule() }
    }

    @objc private func previewShot() {
        guard let image = NSImage(data: png) else { NSSound.beep(); return }
        history?.showOriginal(image, on: panel.screen)
    }

    @objc private func copyShot() {
        if copyPNGToClipboard(png) { hideShot() } else { NSSound.beep() }
    }

    @objc private func saveShot() {
        timer?.invalidate()
        saveScreenshot(png, date: date)
    }

    @objc private func hideShot() { history?.dismissPreview() }

    @objc private func shareShot() {
        guard let full = NSImage(data: png) else { NSSound.beep(); return }
        let picker = NSSharingServicePicker(items: [full])
        self.picker = picker
        picker.delegate = self
        picker.show(relativeTo: bounds, of: self, preferredEdge: .minY)
    }

    nonisolated func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        Task { @MainActor [weak self] in
            self?.picker = nil
            self?.schedule()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard !dragging, let start = pressLocation else { return }
        let point = event.locationInWindow
        guard hypot(point.x - start.x, point.y - start.y) >= 3 else { return }
        pressLocation = nil
        let directory = FileManager.default.temporaryDirectory.appending(path: "YCapture-Drag-\(UUID())")
        let url = directory.appendingPathComponent(AppPreferences.nameTemplate.baseName(for: date) + ".png")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
            try png.write(to: url, options: .atomic)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            NSApp.presentError(error)
            return
        }
        dragging = true
        timer?.invalidate()
        dragDirectory = directory
        let item = NSPasteboardItem()
        item.setString(url.absoluteString, forType: .fileURL)
        item.setData(png, forType: .png)
        let drag = NSDraggingItem(pasteboardWriter: item)
        drag.setDraggingFrame(bounds, contents: image)
        beginDraggingSession(with: [drag], event: event, source: self)
    }

    func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        dragging = false
        if let directory = dragDirectory {
            DispatchQueue.global().asyncAfter(deadline: .now() + 60) { try? FileManager.default.removeItem(at: directory) }
            dragDirectory = nil
        }
        if operation.isEmpty { schedule() } else { hideShot() }
    }
}

// Keep previews independent of disk history, including when caching is disabled.
final class OriginalScreenshotWindow: NSWindow {
    init(image: NSImage, screen: NSScreen) {
        let area = screen.visibleFrame
        let scale = min(1 / screen.backingScaleFactor,
                        area.width * 0.85 / image.size.width, area.height * 0.8 / image.size.height)
        let size = NSSize(width: max(320, ceil(image.size.width * scale)),
                          height: max(200, ceil(image.size.height * scale)))
        let rect = NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2,
                          width: size.width, height: size.height)
        super.init(contentRect: rect, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                   backing: .buffered, defer: false)
        title = L10n.text("preview.title")
        isReleasedWhenClosed = false
        minSize = NSSize(width: 240, height: 160)
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        let scroll = NSScrollView(frame: NSRect(origin: .zero, size: size))
        scroll.drawsBackground = false
        scroll.allowsMagnification = true
        scroll.minMagnification = 1
        scroll.maxMagnification = max(8, 1 / scale)
        let view = NSImageView(frame: scroll.bounds)
        view.image = image
        view.imageScaling = .scaleProportionallyDown
        view.autoresizingMask = [.width, .height]
        scroll.documentView = view
        contentView = scroll
    }

    override func cancelOperation(_ sender: Any?) { performClose(sender) }

    override func close() {
        contentView = nil
        super.close()
    }
}
