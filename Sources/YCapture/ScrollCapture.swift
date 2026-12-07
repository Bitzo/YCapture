import AppKit

@MainActor final class ScrollCapture: NSObject {
    private let source: CaptureSource
    private let region: CGRect
    private let outline: NSWindow
    private let panel: NSPanel
    private let previewWindow: NSWindow
    private let preview = NSImageView()
    private let status = NSTextField(labelWithString: "正在读取选区…")
    private let vertical = ToolbarButton()
    private let horizontal = ToolbarButton()
    private let finish = ToolbarButton()
    private var axis: ScrollStitcher.Axis = .vertical
    private var stitcher: ScrollStitcher?
    private var liveSource: CaptureSource?
    private var sampling: Task<Void, Never>?
    private var finishing = false
    private var completion: ((Bool) -> Void)?

    init(source: CaptureSource, region: CGRect, completion: @escaping (Bool) -> Void) {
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
        preview.setAccessibilityLabel("滚动截图预览")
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
        let back = ToolbarButton()
        let buttons: [(ToolbarButton, ToolbarIcon, String, Selector)] = [
            (vertical, .scrollCapture, "纵向滚动", #selector(changeDirection(_:))),
            (horizontal, .scrollHorizontal, "横向滚动", #selector(changeDirection(_:))),
            (back, .back, "返回选区", #selector(goBack)),
            (finish, .complete, "确认并复制截图", #selector(confirm))
        ]
        for (button, icon, label, action) in buttons {
            button.configure(image: icon.image, label: label, target: self, action: action, width: 31)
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
        status.stringValue = "已切换方向，从当前画面重新开始"
        startSampling()
    }

    private var scrollHint: String { axis == .vertical ? "在选区内上下慢滚" : "在选区内左右慢滚" }

    private func updateDirectionButtons() {
        vertical.isHighlightedTool = axis == .vertical
        horizontal.isHighlightedTool = axis == .horizontal
        vertical.setAccessibilityValue(axis == .vertical ? "已选中" : "")
        horizontal.setAccessibilityValue(axis == .horizontal ? "已选中" : "")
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
                    self?.status.stringValue = "暂时无法读取选区，正在重试…"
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
                status.stringValue = "无法读取选区，正在重试…"
            }
            return
        }
        switch stitcher?.append(frame) {
        case .appended: updatePreview()
        case .unmatched: status.stringValue = "未找到重叠，往回滚一点再继续"
        case .full: status.stringValue = "已达到尺寸上限，可以确认"
        case .unchanged: showProgress()
        case nil: break
        }
    }

    private func showProgress() {
        guard let stitcher else { return }
        status.stringValue = "\(stitcher.width) × \(stitcher.height) px  ·  \(scrollHint)"
    }

    private func updatePreview() {
        guard let stitcher else { return }
        showProgress()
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
        status.stringValue = "正在生成长图…"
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
                self.status.stringValue = "复制失败，可以再次确认"
                return
            }
            self.stop(confirmed: true)
        }
    }

    @objc private func goBack() { stop(confirmed: false) }

    private func stop(confirmed: Bool) {
        let callback = completion
        dismiss()
        callback?(confirmed)
    }
}

private final class ScrollCapturePanel: NSPanel {
    override var canBecomeKey: Bool { true }
}
