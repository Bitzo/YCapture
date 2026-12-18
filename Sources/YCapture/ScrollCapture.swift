import AppKit

@MainActor final class ScrollCapture: NSObject {
    private let source: CaptureSource
    private let region: CGRect
    private let outline: NSWindow
    private let panel: NSPanel
    private let previewWindow: NSWindow
    private let preview = NSImageView()
    private let status = NSTextField(labelWithString: L10n.text("scroll.reading"))
    private let vertical = ToolbarButton()
    private let horizontal = ToolbarButton()
    private let back = ToolbarButton()
    private let finish = ToolbarButton()
    private var statusKey: String? = "scroll.reading" {
        didSet { updateStatus() }
    }
    private var axis: ScrollStitcher.Axis = .vertical
    private var stitcher: ScrollStitcher?
    private var liveSource: CaptureSource?
    private var sampling: Task<Void, Never>?
    private var finishing = false
    private var completion: ((Data?) -> Void)?

    init(source: CaptureSource, region: CGRect, completion: @escaping (Data?) -> Void) {
        self.source = source
        self.region = region
        self.completion = completion
        let screen = source.screen
        let absolute = CGRect(x: screen.frame.minX + region.minX, y: screen.frame.maxY - region.maxY,
                              width: region.width, height: region.height)
        let usable = screen.visibleFrame.insetBy(dx: 10, dy: 10)
        let toolbarFrame = Self.toolbarFrame(beside: absolute, in: usable)
        let previewFrame = Self.previewFrame(beside: absolute, avoiding: toolbarFrame, in: usable)
        let outlineFrame = absolute.insetBy(dx: -3, dy: -3)
        outline = NSWindow(contentRect: outlineFrame, styleMask: .borderless, backing: .buffered, defer: false)
        panel = ScrollCapturePanel(contentRect: toolbarFrame, styleMask: [.borderless, .nonactivatingPanel],
                                   backing: .buffered, defer: false)
        previewWindow = NSWindow(contentRect: previewFrame, styleMask: .borderless, backing: .buffered, defer: false)
        super.init()

        for window in [outline, panel, previewWindow] {
            window.backgroundColor = .clear
            window.isOpaque = false
            window.hasShadow = false
            window.isReleasedWhenClosed = false
            window.level = .floating
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        }
        // Keep the visible stroke outside the sampled rectangle even when it crosses a display edge.
        outline.setFrame(outlineFrame, display: false)
        let border = NSView(frame: CGRect(origin: .zero, size: outlineFrame.size))
        border.wantsLayer = true
        border.layer?.borderColor = NSColor.yuCapAccent.cgColor
        border.layer?.borderWidth = 2
        outline.contentView = border
        outline.ignoresMouseEvents = true

        panel.isFloatingPanel = true
        panel.becomesKeyOnlyIfNeeded = true
        panel.acceptsMouseMovedEvents = true
        panel.hidesOnDeactivate = false
        panel.contentView = makeControls(size: toolbarFrame.size)
        previewWindow.ignoresMouseEvents = true
        let previewCard = Self.card(size: previewFrame.size)
        preview.frame = previewCard.bounds.insetBy(dx: 6, dy: 6)
        preview.imageScaling = .scaleProportionallyUpOrDown
        preview.setAccessibilityLabel(L10n.text("scroll.preview"))
        previewCard.addSubview(preview)
        previewWindow.contentView = previewCard
    }

    func start() {
        outline.orderFrontRegardless()
        previewWindow.orderFrontRegardless()
        panel.orderFrontRegardless()
        startSampling()
    }

    func dismiss() {
        completion = nil
        sampling?.cancel()
        sampling = nil
        panel.orderOut(nil)
        previewWindow.orderOut(nil)
        outline.orderOut(nil)
    }

    private func makeControls(size: CGSize) -> NSView {
        let card = Self.card(size: size)
        let buttons: [(ToolbarButton, ToolbarIcon, String, Selector)] = [
            (vertical, .scrollCapture, "scroll.vertical", #selector(changeDirection(_:))),
            (horizontal, .scrollHorizontal, "scroll.horizontal", #selector(changeDirection(_:))),
            (back, .back, "scroll.back", #selector(goBack)),
            (finish, .complete, "scroll.confirm", #selector(confirm))
        ]
        for (button, icon, key, action) in buttons {
            button.configure(image: icon.image, label: L10n.text(key), target: self, action: action, width: 31)
        }
        updateDirectionButtons()
        back.contentTintColor = .systemRed
        finish.contentTintColor = .systemGreen
        finish.isEnabled = false
        let controls = NSStackView(views: [vertical, horizontal, back, finish])
        controls.spacing = 6
        status.font = .systemFont(ofSize: 11)
        status.textColor = NSColor.white.withAlphaComponent(0.83)
        status.lineBreakMode = .byTruncatingTail
        status.frame = CGRect(x: 12, y: 7, width: size.width - 24, height: 16)
        controls.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(controls)
        card.addSubview(status)
        NSLayoutConstraint.activate([
            controls.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            controls.topAnchor.constraint(equalTo: card.topAnchor, constant: 5)
        ])
        return card
    }

    func refreshLocalization() {
        vertical.updateLabel(L10n.text("scroll.vertical"))
        horizontal.updateLabel(L10n.text("scroll.horizontal"))
        back.updateLabel(L10n.text("scroll.back"))
        finish.updateLabel(L10n.text("scroll.confirm"))
        preview.setAccessibilityLabel(L10n.text("scroll.preview"))
        updateDirectionButtons()
        updateStatus()
    }

    private static func card(size: CGSize) -> NSView {
        let view = NSView(frame: CGRect(origin: .zero, size: size))
        view.appearance = NSAppearance(named: .darkAqua)
        view.wantsLayer = true
        view.layer?.cornerRadius = 10
        view.layer?.backgroundColor = NSColor(srgbRed: 0.057, green: 0.066, blue: 0.084, alpha: 0.96).cgColor
        view.layer?.borderColor = NSColor.white.withAlphaComponent(0.15).cgColor
        view.layer?.borderWidth = 0.65
        return view
    }

    private static func toolbarFrame(beside selection: CGRect, in usable: CGRect) -> CGRect {
        let size = CGSize(width: 222, height: 57)
        let x = min(max(usable.minX, selection.midX - size.width / 2), usable.maxX - size.width)
        let y = min(max(usable.minY, selection.midY - size.height / 2), usable.maxY - size.height)
        let candidates = [CGPoint(x: x, y: selection.minY - size.height - 8),
                          CGPoint(x: x, y: selection.maxY + 8),
                          CGPoint(x: selection.maxX + 8, y: y),
                          CGPoint(x: selection.minX - size.width - 8, y: y)]
        return candidates.map { CGRect(origin: $0, size: size) }.first(where: usable.contains)
            ?? CGRect(x: x, y: usable.minY, width: size.width, height: size.height)
    }

    private static func previewFrame(beside selection: CGRect, avoiding toolbar: CGRect, in usable: CGRect) -> CGRect {
        let size = CGSize(width: min(138, usable.width), height: min(160, usable.height))
        let gap: CGFloat = 6
        let bottom = min(max(selection.minY, usable.minY), usable.maxY - size.height)
        let left = min(max(selection.minX, usable.minX), usable.maxX - size.width)
        let right = min(max(selection.maxX - size.width, usable.minX), usable.maxX - size.width)
        let below = selection.minY - size.height - gap
        let above = selection.maxY + gap
        let candidates = [
            CGPoint(x: selection.maxX + gap, y: bottom),
            CGPoint(x: selection.minX - size.width - gap, y: bottom),
            CGPoint(x: right, y: below), CGPoint(x: left, y: below),
            CGPoint(x: right, y: above), CGPoint(x: left, y: above),
            CGPoint(x: right, y: bottom), CGPoint(x: left, y: bottom),
            CGPoint(x: right, y: min(toolbar.maxY + gap, usable.maxY - size.height)),
            CGPoint(x: left, y: min(toolbar.maxY + gap, usable.maxY - size.height))
        ]
        return candidates.map { CGRect(origin: $0, size: size) }
            .first { usable.contains($0) && !$0.intersects(toolbar) }
            ?? CGRect(x: right, y: bottom, width: size.width, height: size.height)
    }

    @objc private func changeDirection(_ sender: ToolbarButton) {
        let next: ScrollStitcher.Axis = sender === vertical ? .vertical : .horizontal
        guard !finishing, axis != next else { return }
        axis = next
        updateDirectionButtons()
        stitcher = nil
        finish.isEnabled = false
        preview.image = nil
        statusKey = "scroll.directionChanged"
        startSampling()
    }

    private var scrollHint: String { axis == .vertical ? L10n.text("scroll.vertical.help") : L10n.text("scroll.horizontal.help") }

    private func updateDirectionButtons() {
        vertical.isHighlightedTool = axis == .vertical
        horizontal.isHighlightedTool = axis == .horizontal
        vertical.setAccessibilityValue(axis == .vertical ? L10n.text("common.selected") : "")
        horizontal.setAccessibilityValue(axis == .horizontal ? L10n.text("common.selected") : "")
    }

    private func captureFrame() async throws -> CGImage {
        if let liveSource { return try await liveSource.image(region: region) }
        let filtered = try await source.excludingScrollWindows([outline.windowNumber, panel.windowNumber, previewWindow.windowNumber])
        try Task.checkCancellation()
        liveSource = filtered
        return try await filtered.image(region: region)
    }

    private func startSampling() {
        let previous = sampling
        previous?.cancel()
        sampling = Task { [weak self] in
            await previous?.value
            // Let the previous overlay disappear and the underlying application regain focus.
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(180))
                    guard let self else { return }
                    let frame = try await self.captureFrame()
                    guard !Task.isCancelled else { return }
                    self.consume(frame)
                } catch is CancellationError {
                    return
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.statusKey = "scroll.readRetryTemporary"
                }
            }
        }
    }

    private func consume(_ frame: CGImage) {
        guard stitcher != nil else {
            stitcher = ScrollStitcher(first: frame, axis: axis)
            if stitcher != nil {
                finish.isEnabled = true
                updatePreview()
            } else {
                statusKey = "scroll.readRetry"
            }
            return
        }
        switch stitcher?.append(frame) {
        case .appended: updatePreview()
        case .unmatched: statusKey = "scroll.unmatched"
        case .full: statusKey = "scroll.limit"
        case .unchanged: statusKey = nil
        case nil: break
        }
    }

    private func updateStatus() {
        if let statusKey {
            status.stringValue = L10n.text(statusKey)
        } else if let stitcher {
            status.stringValue = "\(stitcher.width) × \(stitcher.height) px  ·  \(scrollHint)"
        }
        status.toolTip = status.stringValue
    }

    private func updatePreview() {
        guard let stitcher else { return }
        statusKey = nil
        let scale = source.screen.backingScaleFactor
        guard let image = stitcher.preview(maxWidth: Int(preview.bounds.width * scale),
                                           maxHeight: Int(preview.bounds.height * scale)) else { return }
        preview.image = NSImage(cgImage: image, size: CGSize(width: CGFloat(image.width) / scale,
                                                            height: CGFloat(image.height) / scale))
    }

    @objc private func confirm() {
        guard !finishing, stitcher != nil else { return }
        finishing = true
        finish.isEnabled = false
        statusKey = "scroll.processing"
        let previous = sampling
        previous?.cancel()
        sampling = Task { [weak self] in
            await previous?.value
            guard !Task.isCancelled, let self else { return }
            // Include the last position if the user confirmed between samples.
            let lastFrame = try? await self.captureFrame()
            guard !Task.isCancelled else { return }
            if let lastFrame { _ = self.stitcher?.append(lastFrame) }
            guard let image = self.stitcher?.image(),
                  let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]),
                  copyPNGToClipboard(data) else {
                self.finishing = false
                self.finish.isEnabled = true
                self.statusKey = "scroll.copyRetry"
                return
            }
            self.stop(data)
        }
    }

    @objc private func goBack() { stop(nil) }

    private func stop(_ data: Data?) {
        let callback = completion
        dismiss()
        callback?(data)
    }
}

private final class ScrollCapturePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
