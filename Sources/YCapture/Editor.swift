import AppKit

struct CaptureOverlay {
    let window: CaptureWindow
    let region: CGRect
}

struct PinSnapshot {
    let document: ScreenshotDocument
    let preview: CGImage
    let screenFrame: CGRect?
}

final class ScreenshotEditor: NSWindowController {
    private let canvas: AnnotationCanvas
    private let capturedAt = Date()
    private var toolButtons: [ToolbarButton] = []
    private let undoButton = ToolbarButton()
    private let redoButton = ToolbarButton()
    private let pinImage: (PinSnapshot) -> Void
    var onClose: (() -> Void)?
    private let overlay: CaptureOverlay?
    private var cropFrame: CropFrameView?
    private var pinnedRegion: CGRect?
    private let options = NSStackView()
    private weak var primarySlider: StyleSlider?
    private var floatingToolbar: FloatingToolbar?
    private let colorWell = NSColorWell(style: .minimal)
    private lazy var colorSwatch = ToolbarColorSwatch(well: colorWell)
    private let decorationWell = NSColorWell(style: .minimal)
    private lazy var decorationSwatch = ToolbarColorSwatch(well: decorationWell)
    private let markerWell = NSColorWell(style: .minimal)
    private lazy var markerSwatch = ToolbarColorSwatch(well: markerWell)
    private let placementHint = NSTextField(labelWithString: "")
    private var currentTool: DrawingTool? { canvas.selectedTool ?? canvas.tool }

    init(image: CGImage, screen: NSScreen, overlay: CaptureOverlay? = nil,
         pinnedDocument: ScreenshotDocument? = nil, pin: @escaping (PinSnapshot) -> Void) {
        self.overlay = overlay
        pinImage = pin
        let backingScale = pinnedDocument?.backingScale ?? screen.backingScaleFactor
        let available = screen.visibleFrame.insetBy(dx: 12, dy: 12)
        if let overlay {
            let size = pinnedDocument == nil ? screen.frame.size : overlay.region.size
            canvas = AnnotationCanvas(image: image, displayScale: size.width / CGFloat(image.width),
                                      backingScale: backingScale, heightScale: size.height / CGFloat(image.height),
                                      annotations: pinnedDocument?.annotations ?? [])
            super.init(window: overlay.window)
            overlay.window.level = .floating
            installOverlay(overlay, desktop: pinnedDocument == nil ? image : nil, screen: screen)
        } else {
            let scale = min(1 / backingScale, (available.width - 20) / CGFloat(image.width))
            canvas = AnnotationCanvas(image: image, displayScale: scale, backingScale: backingScale)
            let width = min(available.width, max(620, canvas.frame.width))
            let viewport = min(canvas.frame.height, max(80, available.height - 130))
            let panel = EditorPanel(contentRect: CGRect(x: 0, y: 0, width: width, height: viewport + 106),
                                    styleMask: [.titled, .closable], backing: .buffered, defer: false)
            panel.title = AppInfo.name
            panel.isReleasedWhenClosed = false
            super.init(window: panel)
            installLongImage(in: panel, width: width, height: viewport)
            panel.setFrameOrigin(CGPoint(x: available.midX - panel.frame.width / 2,
                                         y: available.midY - panel.frame.height / 2))
        }
        canvas.onHistoryChange = { [weak self] in
            self?.refreshHistory()
            self?.refreshCropCursor()
        }
        canvas.onSelectionChange = { [weak self] in
            self?.refreshOptions()
            self?.refreshCropCursor()
        }
        canvas.onCalloutPlacementChange = { [weak self] in self?.refreshPlacementHint() }
        canvas.onScrollAdjustment = { [weak self] event in
            guard let self, self.overlay != nil, let slider = self.primarySlider else { return false }
            return slider.adjust(with: event)
        }
        refreshHistory()
    }

    required init?(coder: NSCoder) { nil }

    private func installOverlay(_ overlay: CaptureOverlay, desktop: CGImage?, screen: NSScreen) {
        let bounds = CGRect(origin: .zero, size: screen.frame.size)
        let region = CGRect(x: overlay.region.minX, y: bounds.height - overlay.region.maxY,
                            width: overlay.region.width, height: overlay.region.height)
        let background = EditorBackdrop(frame: bounds, image: desktop)
        let viewport = NSView(frame: region)
        viewport.clipsToBounds = true
        viewport.addSubview(canvas)
        background.addSubview(viewport)

        let visible = screen.visibleFrame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
            .insetBy(dx: 10, dy: 10)
        let toolbar = makeToolbar(in: background, available: visible)
        if desktop != nil {
            let updateRegion: (CGRect) -> Void = { [weak canvas, weak viewport] rect in
                viewport?.frame = rect
                canvas?.setFrameOrigin(CGPoint(x: -rect.minX, y: -rect.minY))
                toolbar.place(beside: rect)
            }
            let handles = CropFrameView(frame: bounds, region: region, canMove: { [weak canvas] in
                canvas?.allowsCropMovement == true
            }, onChange: updateRegion)
            background.addSubview(handles, positioned: .below, relativeTo: toolbar.cards)
            cropFrame = handles
            updateRegion(region)
        } else {
            pinnedRegion = region
            viewport.wantsLayer = true
            viewport.layer?.borderColor = NSColor.yuCapAccent.cgColor
            viewport.layer?.borderWidth = 1.5
            toolbar.place(beside: region)
        }
        overlay.window.contentView = background
    }

    private func refreshCropCursor() {
        if let cropFrame { window?.invalidateCursorRects(for: cropFrame) }
    }

    private func installLongImage(in panel: NSPanel, width: CGFloat, height: CGFloat) {
        let content = NSView(frame: CGRect(x: 0, y: 0, width: width, height: height + 106))
        let scroll = NSScrollView(frame: CGRect(x: 0, y: 106, width: width, height: height))
        scroll.hasVerticalScroller = canvas.frame.height > height
        scroll.scrollerStyle = .overlay
        scroll.documentView = canvas
        scroll.backgroundColor = .windowBackgroundColor
        scroll.contentView.scroll(to: CGPoint(x: 0, y: max(0, canvas.frame.height - height)))
        scroll.reflectScrolledClipView(scroll.contentView)
        content.addSubview(scroll)
        makeToolbar(in: content, available: content.bounds.insetBy(dx: 8, dy: 6)).place(beside: scroll.frame)
        panel.contentView = content
    }

    private func makeToolbar(in parent: NSView, available: CGRect) -> FloatingToolbar {
        let primary = NSStackView()
        primary.spacing = 2
        primary.alignment = .centerY
        let buttonCount = DrawingTool.allCases.count + 7
        // Reserve space for group separators, inter-button gaps and the card's insets.
        let buttonWidth = min(30, floor((available.width - CGFloat(buttonCount * 2 + 35)) / CGFloat(buttonCount)))
        for (index, tool) in DrawingTool.allCases.enumerated() {
            if tool == .pen || tool == .mosaic { primary.addArrangedSubview(divider()) }
            let button = ToolbarButton()
            configure(button, image: tool.toolbarImage, label: "\(tool.label)  ·  \(tool.shortcut.uppercased())", action: #selector(selectTool(_:)), width: buttonWidth)
            button.tag = index
            primary.addArrangedSubview(button)
            toolButtons.append(button)
        }
        primary.addArrangedSubview(divider())
        configure(undoButton, icon: .undo, label: "撤销（⌘Z）", action: #selector(undo), width: buttonWidth)
        configure(redoButton, icon: .redo, label: "重做（⇧⌘Z）", action: #selector(redo), width: buttonWidth)
        primary.addArrangedSubview(undoButton)
        primary.addArrangedSubview(redoButton)
        primary.addArrangedSubview(divider())
        let actions: [(ToolbarIcon, String, Selector)] = [
            (.copy, "复制", #selector(copyImage)),
            (.save, "保存 PNG", #selector(saveImage)),
            (.pin, "钉图", #selector(pin)),
            (.close, "关闭", #selector(closeEditor)),
            (.complete, "完成（复制并关闭）", #selector(copyImage))
        ]
        for (icon, label, action) in actions {
            let button = ToolbarButton()
            configure(button, icon: icon, label: label, action: action, width: buttonWidth)
            switch icon {
            case .close: button.contentTintColor = .systemRed
            case .complete: button.contentTintColor = .systemGreen
            default: break
            }
            primary.addArrangedSubview(button)
        }
        options.spacing = 6
        options.alignment = .centerY
        options.setContentHuggingPriority(.required, for: .horizontal)
        configureColorWell(colorWell, swatch: colorSwatch, label: "颜色", action: #selector(changeColor))
        configureColorWell(decorationWell, swatch: decorationSwatch, label: "背景或边框颜色", action: #selector(changeDecorationColor))
        configureColorWell(markerWell, swatch: markerSwatch, label: "备注点和连线颜色", action: #selector(changeMarkerColor))
        placementHint.font = .systemFont(ofSize: 11, weight: .medium)
        placementHint.textColor = NSColor(white: 0.76, alpha: 1)

        let toolbar = FloatingToolbar(primary: card(primary), options: card(options, rowHeight: 29),
                                      parent: parent, available: available)
        floatingToolbar = toolbar
        refreshOptions()
        return toolbar
    }

    private func card(_ row: NSStackView, rowHeight: CGFloat = 33) -> ToolbarCard {
        let card = NSVisualEffectView()
        card.material = .hudWindow
        card.blendingMode = .withinWindow
        card.state = .active
        card.appearance = NSAppearance(named: .darkAqua)
        card.wantsLayer = true
        card.layer?.cornerRadius = 12
        card.layer?.masksToBounds = true
        card.layer?.backgroundColor = NSColor(srgbRed: 0.057, green: 0.066, blue: 0.084, alpha: 0.95).cgColor
        card.layer?.borderWidth = 0.65
        card.layer?.borderColor = NSColor.white.withAlphaComponent(0.15).cgColor
        row.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: 7),
            row.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -7),
            row.topAnchor.constraint(equalTo: card.topAnchor, constant: 4),
            row.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -4),
            row.heightAnchor.constraint(equalToConstant: rowHeight)
        ])
        return ToolbarCard(view: card, row: row, height: rowHeight + 8)
    }

    private func divider() -> NSView {
        let line = NSView()
        line.wantsLayer = true
        line.layer?.backgroundColor = NSColor.white.withAlphaComponent(0.15).cgColor
        line.widthAnchor.constraint(equalToConstant: 1).isActive = true
        line.heightAnchor.constraint(equalToConstant: 16).isActive = true
        return line
    }

    private func configure(_ button: ToolbarButton, icon: ToolbarIcon, label: String, action: Selector, width: CGFloat = 31) {
        configure(button, image: icon.image, label: label, action: action, width: width)
    }

    private func configure(_ button: ToolbarButton, image: NSImage?, label: String, action: Selector, width: CGFloat) {
        button.image = image
        button.title = image == nil ? label : ""
        button.toolTip = label
        button.setAccessibilityLabel(label)
        button.isBordered = false
        button.target = self
        button.action = action
        button.imagePosition = .imageOnly
        button.contentTintColor = .white
        button.heightAnchor.constraint(equalToConstant: 29).isActive = true
        button.widthAnchor.constraint(equalToConstant: width).isActive = true
        button.wantsLayer = true
    }

    private func refreshOptions() {
        let tool = currentTool
        let isEditing = canvas.selectedTool != nil
        for (index, button) in toolButtons.enumerated() {
            let active = DrawingTool.allCases[index] == tool
            button.isHighlightedTool = active
            button.setAccessibilityValue(active ? "已选中" : "")
        }
        deactivateColorWells()
        primarySlider = nil
        for view in options.arrangedSubviews {
            options.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        guard let tool, let style = canvas.activeStyle else {
            floatingToolbar?.showOptions(false)
            return
        }
        let title = NSTextField(labelWithString: tool.label)
        title.font = .systemFont(ofSize: 12, weight: .semibold)
        title.textColor = isEditing ? .yuCapAccent : NSColor(white: 0.97, alpha: 1)
        options.addArrangedSubview(title)
        options.addArrangedSubview(divider())
        if tool.usesColor {
            colorWell.color = style.color
            colorSwatch.needsDisplay = true
            options.addArrangedSubview(colorSwatch)
        }
        if tool.usesText {
            addIconGroup([.plainText, .solidText, .borderText], labels: TextDecoration.allCases.map(\.label),
                         selection: TextDecoration.allCases.firstIndex(of: style.decoration),
                         label: "文字背景样式", action: #selector(changeDecoration(_:)))
            if style.decoration != .plain {
                decorationWell.color = style.decorationColor
                decorationSwatch.needsDisplay = true
                options.addArrangedSubview(decorationSwatch)
            }
        }
        if tool == .mosaic {
            addIconGroup([.mosaic, .blur], labels: MosaicMode.allCases.map(\.label),
                         selection: MosaicMode.allCases.firstIndex(of: style.mosaicMode),
                         label: "马赛克模式", action: #selector(changeMosaicMode(_:)))
        }
        if let label = tool.sizeLabel {
            let caption = tool == .mosaic && style.mosaicMode == .blurred ? "模糊强度" : label
            addSlider(caption, value: style.size, range: tool.sizeRange, action: #selector(changeSize(_:)))
        }
        if tool.usesOpacity {
            addSlider(tool == .focus ? "遮罩浓度" : "不透明度", value: style.opacity, range: 10...85,
                      suffix: "%", action: #selector(changeOpacity(_:)))
        }
        if tool == .callout {
            options.addArrangedSubview(divider())
            addIconGroup([.markerDot, .markerRing, .markerDiamond], labels: CalloutMarker.allCases.map(\.label),
                         selection: CalloutMarker.allCases.firstIndex(of: style.marker),
                         label: "备注点样式", action: #selector(changeMarker(_:)))
            markerWell.color = style.markerColor
            markerSwatch.needsDisplay = true
            options.addArrangedSubview(markerSwatch)
            if !isEditing {
                refreshPlacementHint()
                options.addArrangedSubview(placementHint)
            }
        }
        if isEditing {
            options.addArrangedSubview(divider())
            if tool.usesText {
                let edit = ToolbarButton()
                configure(edit, icon: .edit, label: "修改文字（Return）", action: #selector(editText))
                options.addArrangedSubview(edit)
            }
            let delete = ToolbarButton()
            configure(delete, icon: .delete, label: "删除标注（退格）", action: #selector(deleteAnnotation))
            options.addArrangedSubview(delete)
        }
        floatingToolbar?.showOptions(true)
    }

    private func addIconGroup(_ icons: [ToolbarIcon], labels: [String], selection: Int?, label: String, action: Selector) {
        let images = zip(icons, labels).map { icon, name in
            let image = icon.image.copy() as! NSImage
            image.accessibilityDescription = name
            return image
        }
        let control = NSSegmentedControl(images: images, trackingMode: .selectOne, target: self, action: action)
        control.segmentStyle = .rounded
        control.selectedSegment = selection ?? 0
        control.setAccessibilityLabel(label)
        for (index, tooltip) in labels.enumerated() {
            control.setToolTip(tooltip, forSegment: index)
            control.setWidth(28, forSegment: index)
        }
        control.setContentHuggingPriority(.required, for: .horizontal)
        options.addArrangedSubview(control)
    }

    @objc private func changeMosaicMode(_ sender: NSSegmentedControl) {
        guard MosaicMode.allCases.indices.contains(sender.selectedSegment) else { return }
        let mode = MosaicMode.allCases[sender.selectedSegment]
        canvas.changeStyle { $0.mosaicMode = mode }
        refreshOptions()
    }

    private func configureColorWell(_ well: NSColorWell, swatch: ToolbarColorSwatch, label: String, action: Selector) {
        well.target = self
        well.action = action
        well.toolTip = label
        well.setAccessibilityLabel(label)
        swatch.toolTip = label
        swatch.setAccessibilityLabel(label)
        swatch.widthAnchor.constraint(equalToConstant: 24).isActive = true
        swatch.heightAnchor.constraint(equalToConstant: 24).isActive = true
    }

    private func deactivateColorWells() {
        colorWell.deactivate()
        decorationWell.deactivate()
        markerWell.deactivate()
    }

    private func refreshPlacementHint() {
        placementHint.stringValue = canvas.isPlacingCallout ? "点击文字位置" : "点击备注点"
    }

    @objc private func changeDecoration(_ sender: NSSegmentedControl) {
        guard TextDecoration.allCases.indices.contains(sender.selectedSegment) else { return }
        let decoration = TextDecoration.allCases[sender.selectedSegment]
        canvas.changeStyle { $0.decoration = decoration }
        refreshOptions()
    }

    @objc private func changeMarker(_ sender: NSSegmentedControl) {
        guard CalloutMarker.allCases.indices.contains(sender.selectedSegment) else { return }
        let marker = CalloutMarker.allCases[sender.selectedSegment]
        canvas.changeStyle { $0.marker = marker }
    }

    @objc private func changeDecorationColor() {
        decorationSwatch.needsDisplay = true
        canvas.changeStyle { $0.decorationColor = decorationWell.color }
    }

    @objc private func changeMarkerColor() {
        markerSwatch.needsDisplay = true
        canvas.changeStyle { $0.markerColor = markerWell.color }
    }

    private func addSlider(_ label: String, value: CGFloat, range: ClosedRange<Double>,
                           suffix: String = "", action: Selector) {
        let caption = NSTextField(labelWithString: label)
        caption.font = .systemFont(ofSize: 11, weight: .medium)
        caption.textColor = NSColor(white: 0.76, alpha: 1)
        options.addArrangedSubview(caption)
        let slider = StyleSlider(frame: .zero)
        slider.cell = ToolbarSliderCell()
        slider.minValue = range.lowerBound
        slider.maxValue = range.upperBound
        slider.doubleValue = value
        slider.target = self
        slider.action = action
        slider.widthAnchor.constraint(equalToConstant: 70).isActive = true
        slider.isContinuous = true
        slider.onStartTracking = { [weak self] in self?.canvas.beginStyleDrag() }
        slider.onStopTracking = { [weak self] in
            guard let self else { return }
            self.canvas.endStyleDrag()
            if !self.canvas.isEditingText { self.window?.makeFirstResponder(self.canvas) }
        }
        slider.setAccessibilityLabel(label)
        slider.toolTip = "\(label) · 可用滚轮调整"
        if primarySlider == nil { primarySlider = slider }
        slider.suffix = suffix
        slider.readout.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        slider.readout.textColor = NSColor(white: 0.91, alpha: 1)
        slider.readout.widthAnchor.constraint(equalToConstant: 29).isActive = true
        slider.refreshValue()
        options.addArrangedSubview(slider)
        options.addArrangedSubview(slider.readout)
    }

    @objc private func selectTool(_ sender: NSButton) {
        deactivateColorWells()
        let tool = DrawingTool.allCases[sender.tag]
        canvas.choose(canvas.tool == tool && canvas.selectedTool == nil ? nil : tool)
        window?.makeFirstResponder(canvas)
    }

    @objc private func changeColor() {
        let color = colorWell.color
        colorSwatch.needsDisplay = true
        canvas.changeStyle { $0.color = color }
    }

    @objc private func changeSize(_ sender: StyleSlider) {
        canvas.changeStyle { $0.size = sender.doubleValue.rounded() }
        sender.refreshValue()
    }

    @objc private func changeOpacity(_ sender: StyleSlider) {
        canvas.changeStyle { $0.opacity = sender.doubleValue.rounded() }
        sender.refreshValue()
    }

    @objc private func editText() { canvas.editSelectionText() }
    @objc private func deleteAnnotation() {
        canvas.deleteSelection()
        window?.makeFirstResponder(canvas)
    }

    private func refreshHistory() {
        undoButton.isEnabled = canvas.canUndo
        redoButton.isEnabled = canvas.canRedo
    }

    @objc private func undo() { canvas.undo() }
    @objc private func redo() { canvas.redo() }
    @objc private func closeEditor() { close() }

    private func png() -> Data? {
        guard let image = canvas.output(crop: cropFrame?.region) else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    @objc private func copyImage() {
        guard let data = png() else { showFailure("无法生成图片"); return }
        let clipboard = NSPasteboard.general
        clipboard.clearContents()
        if clipboard.setData(data, forType: .png) { close() }
        else { showFailure("复制失败") }
    }

    @objc private func saveImage() {
        guard let window, let data = png() else { showFailure("无法生成图片"); return }
        deactivateColorWells()
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        let folder = AppPreferences.saveFolder
        panel.directoryURL = folder
        panel.nameFieldStringValue = AppPreferences.nameTemplate.availablePNGName(for: capturedAt, in: folder)
        let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try data.write(to: url, options: .atomic)
                self?.close()
            } catch {
                NSApp.presentError(error)
            }
        }
        if overlay == nil { panel.beginSheetModal(for: window, completionHandler: completion) }
        else { panel.begin(completionHandler: completion) }
    }

    @objc private func pin() {
        let crop = cropFrame?.region
        guard let preview = canvas.output(crop: crop), let document = canvas.document(crop: crop) else {
            showFailure("无法生成图片")
            return
        }
        let screenFrame = (crop ?? pinnedRegion).flatMap { window?.convertToScreen($0) }
        pinImage(PinSnapshot(document: document, preview: preview, screenFrame: screenFrame))
        close()
    }

    private func showFailure(_ message: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.runModal()
    }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.acceptsMouseMovedEvents = true
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(canvas)
    }

    override func close() {
        deactivateColorWells()
        super.close()
    }
}

private struct ToolbarCard {
    let view: NSVisualEffectView
    let row: NSStackView
    let height: CGFloat

    var width: CGFloat {
        let controls = row.arrangedSubviews.filter { !$0.isHidden }
        let gaps = CGFloat(max(0, controls.count - 1)) * row.spacing
        return ceil(controls.reduce(gaps + 14) { $0 + $1.fittingSize.width })
    }
}

private final class FloatingToolbar {
    let cards = NSView()
    private let primary: ToolbarCard
    private let options: ToolbarCard
    private let available: CGRect
    private var selection: CGRect?

    init(primary: ToolbarCard, options: ToolbarCard, parent: NSView, available: CGRect) {
        self.primary = primary
        self.options = options
        self.available = available
        cards.addSubview(primary.view)
        cards.addSubview(options.view)
        options.view.isHidden = true
        parent.addSubview(cards)
    }

    func showOptions(_ show: Bool) {
        options.view.isHidden = !show
        if let selection { place(beside: selection) }
    }

    func place(beside selection: CGRect) {
        self.selection = selection
        let primaryWidth = primary.width
        let optionWidth = options.view.isHidden ? 0 : options.width
        let optionsHeight = options.view.isHidden ? 0 : options.height + 5
        let width = max(primaryWidth, optionWidth)
        let height = primary.height + optionsHeight
        let x = max(available.minX, min(selection.minX, available.maxX - width))
        let below = selection.minY - 8 - height
        let above = selection.maxY + 8
        let y = below >= available.minY ? below : (above + height <= available.maxY ? above : available.minY)

        cards.frame = CGRect(x: x, y: y, width: width, height: height)
        primary.view.frame = CGRect(x: 0, y: optionsHeight, width: primaryWidth, height: primary.height)
        options.view.frame = CGRect(x: 0, y: 0, width: optionWidth, height: options.height)
    }
}

private final class ToolbarButton: NSButton {
    private var tracking: NSTrackingArea?
    private var isHovered = false
    var isHighlightedTool = false { didSet { refreshAppearance() } }

    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let updated = NSTrackingArea(rect: .zero, options: [.activeInActiveApp, .mouseEnteredAndExited, .inVisibleRect],
                                     owner: self, userInfo: nil)
        addTrackingArea(updated)
        tracking = updated
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; refreshAppearance() }
    override func mouseExited(with event: NSEvent) { isHovered = false; refreshAppearance() }

    private func refreshAppearance() {
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if isHighlightedTool || (isHovered && isEnabled) {
            let side = min(27, min(bounds.width, bounds.height) - 2)
            let rect = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2, width: side, height: side)
            let plate = NSBezierPath(roundedRect: rect, xRadius: 6, yRadius: 6)
            let color = isHighlightedTool ? NSColor.yuCapAccent : NSColor.white.withAlphaComponent(0.10)
            color.setFill()
            plate.fill()
        }
        super.draw(dirtyRect)
    }
}

private final class ToolbarColorSwatch: NSView {
    private let well: NSColorWell

    init(well: NSColorWell) {
        self.well = well
        super.init(frame: .zero)
        well.frame = bounds
        well.autoresizingMask = [.width, .height]
        // Keep the native picker and its anchor; paint one stable swatch over its control states.
        well.alphaValue = 0.001
        addSubview(well)
        toolTip = "选择颜色"
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel("选择颜色")
    }

    required init?(coder: NSCoder) { nil }

    override func hitTest(_ point: NSPoint) -> NSView? {
        bounds.contains(convert(point, from: superview)) ? well : nil
    }

    override func accessibilityPerformPress() -> Bool {
        well.performClick(nil)
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        let rect = CGRect(x: bounds.midX - 8, y: bounds.midY - 8, width: 16, height: 16)
        let circle = NSBezierPath(ovalIn: rect)
        well.color.setFill()
        circle.fill()
        NSColor.white.withAlphaComponent(0.85).setStroke()
        circle.lineWidth = 1
        circle.stroke()
    }
}

private final class ToolbarSliderCell: NSSliderCell {
    override func drawBar(inside rect: NSRect, flipped: Bool) {
        let thickness: CGFloat = 3
        let track = CGRect(x: rect.minX, y: rect.midY - thickness / 2, width: rect.width, height: thickness)
        let base = NSBezierPath(roundedRect: track, xRadius: thickness / 2, yRadius: thickness / 2)
        NSColor.white.withAlphaComponent(0.16).setFill()
        base.fill()

        let knob = knobRect(flipped: flipped)
        let width = min(track.width, max(0, knob.midX - track.minX))
        if width > 0 {
            let fill = CGRect(x: track.minX, y: track.minY, width: width, height: thickness)
            NSColor.yuCapAccent.setFill()
            NSBezierPath(roundedRect: fill, xRadius: thickness / 2, yRadius: thickness / 2).fill()
        }
    }

    override func drawKnob(_ knobRect: NSRect) {
        let diameter: CGFloat = 10
        let rect = CGRect(x: knobRect.midX - diameter / 2, y: knobRect.midY - diameter / 2,
                          width: diameter, height: diameter)
        NSColor(white: 0.97, alpha: 1).setFill()
        NSBezierPath(ovalIn: rect).fill()
    }
}

private final class StyleSlider: NSSlider {
    var onStartTracking: (() -> Void)?
    var onStopTracking: (() -> Void)?

    override func mouseDown(with event: NSEvent) {
        onStartTracking?()
        super.mouseDown(with: event)
        onStopTracking?()
    }

    private var scrollRemainder: CGFloat = 0

    @discardableResult
    func adjust(with event: NSEvent) -> Bool {
        let delta = event.scrollingDeltaY
        guard isEnabled, delta != 0, abs(delta) >= abs(event.scrollingDeltaX) else { return false }
        if event.momentumPhase != [] { return true }
        let step: CGFloat
        if event.hasPreciseScrollingDeltas {
            if event.phase == .began || (delta > 0) != (scrollRemainder > 0) { scrollRemainder = 0 }
            scrollRemainder += delta / 7
            step = scrollRemainder.rounded(.towardZero)
            scrollRemainder -= step
        } else {
            step = delta > 0 ? 1 : -1
        }
        let value = min(maxValue, max(minValue, doubleValue + step))
        if value != doubleValue {
            doubleValue = value
            _ = sendAction(action, to: target)
        }
        return true
    }

    override func scrollWheel(with event: NSEvent) {
        if !adjust(with: event) { super.scrollWheel(with: event) }
    }

    let readout = NSTextField(labelWithString: "")
    var suffix = ""

    func refreshValue() { readout.stringValue = "\(Int(doubleValue.rounded()))\(suffix)" }
}

private final class EditorBackdrop: NSView {
    private let image: NSImage?

    init(frame: CGRect, image: CGImage?) {
        self.image = image.map { NSImage(cgImage: $0, size: frame.size) }
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        if let image { image.draw(in: bounds) }
        else {
            NSColor.clear.setFill()
            dirtyRect.fill(using: .copy)
        }
        NSColor.black.withAlphaComponent(0.54).setFill()
        bounds.fill(using: .sourceOver)
    }
}

private final class EditorPanel: NSPanel {
    override func cancelOperation(_ sender: Any?) { windowController?.close() }
}
