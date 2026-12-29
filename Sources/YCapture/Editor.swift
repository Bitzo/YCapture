import AppKit
import SwiftUI

enum EditorActionShortcut: String {
    case scrollCapture = "s"
    case airDrop = "d"

    var label: String { rawValue.uppercased() }
}

struct CaptureOverlay {
    let window: CaptureWindow
    let region: CGRect
    let imageRegion: CGRect
    let source: CaptureSource?
    let desktopApp: NSRunningApplication?
    let desktopSnapshot: CGImage?

    init(window: CaptureWindow, region: CGRect, source: CaptureSource? = nil,
         desktopApp: NSRunningApplication? = nil, desktopSnapshot: CGImage? = nil, imageRegion: CGRect? = nil) {
        self.window = window
        self.region = region
        self.imageRegion = imageRegion ?? region
        self.source = source
        self.desktopApp = desktopApp
        self.desktopSnapshot = desktopSnapshot
    }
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
    private var actionLabels: [(button: ToolbarButton, label: () -> String)] = []
    private let undoButton = ToolbarButton()
    private let redoButton = ToolbarButton()
    private let pinImage: (PinSnapshot) -> Void
    var onOutput: ((Data, Date) -> Void)?
    var onClose: (() -> Void)?
    private let overlay: CaptureOverlay?
    private var cropFrame: CropFrameView?
    private var scrollCapture: ScrollCapture?
    private var fixedRegion: CGRect?
    private let options = NSStackView()
    private weak var primarySlider: StyleSlider?
    private var floatingToolbar: FloatingToolbar?
    private let colorPicker = ToolbarColorPicker()
    private let colorSwatch = ToolbarColorSwatch()
    private let shapeFillSwatch = ToolbarColorSwatch()
    private let decorationSwatch = ToolbarColorSwatch()
    private let markerSwatch = ToolbarColorSwatch()
    private var currentTool: DrawingTool? { canvas.selectedTool ?? canvas.tool }

    init(image: CGImage, screen: NSScreen, overlay: CaptureOverlay? = nil,
         pinnedDocument: ScreenshotDocument? = nil, pin: @escaping (PinSnapshot) -> Void) {
        self.overlay = overlay
        pinImage = pin
        let backingScale = pinnedDocument?.backingScale ?? screen.backingScaleFactor
        let available = screen.visibleFrame.insetBy(dx: 12, dy: 12)
        if let overlay {
            let desktop = overlay.source != nil ? image : overlay.desktopSnapshot
            let size = overlay.source != nil ? screen.frame.size : overlay.imageRegion.size
            canvas = AnnotationCanvas(image: image, displayScale: size.width / CGFloat(image.width),
                                      backingScale: backingScale, heightScale: size.height / CGFloat(image.height),
                                      annotations: pinnedDocument?.annotations ?? [])
            super.init(window: overlay.window)
            overlay.window.level = .floating
            installOverlay(overlay, desktop: desktop, screen: screen)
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
        canvas.onScrollAdjustment = { [weak self] event in
            guard let self, self.overlay != nil, let slider = self.primarySlider else { return false }
            return slider.adjust(with: event)
        }
        canvas.onComplete = { [weak self] in self?.copyImage() }
        canvas.onActionShortcut = { [weak self] shortcut in
            switch shortcut {
            case .scrollCapture: self?.beginScrollCapture()
            case .airDrop: self?.airDropImage()
            }
        }
        refreshHistory()
    }

    required init?(coder: NSCoder) { nil }

    func refreshLocalization() {
        for (button, label) in actionLabels { button.updateLabel(label()) }
        shapeFillSwatch.toolTip = L10n.text("style.fillColor")
        shapeFillSwatch.setAccessibilityLabel(shapeFillSwatch.toolTip)
        decorationSwatch.toolTip = L10n.text("style.decorationColor")
        decorationSwatch.setAccessibilityLabel(decorationSwatch.toolTip)
        markerSwatch.toolTip = L10n.text("style.markerColor")
        markerSwatch.setAccessibilityLabel(markerSwatch.toolTip)
        canvas.refreshLocalization()
        scrollCapture?.refreshLocalization()
        refreshOptions()
    }

    private func installOverlay(_ overlay: CaptureOverlay, desktop: CGImage?, screen: NSScreen) {
        let bounds = CGRect(origin: .zero, size: screen.frame.size)
        let region = CGRect(x: overlay.region.minX, y: bounds.height - overlay.region.maxY,
                            width: overlay.region.width, height: overlay.region.height)
        let background = EditorBackdrop(frame: bounds, image: desktop)
        background.onMouseDown = { [weak canvas] in canvas?.dismissOnBackgroundClick() == true }
        let viewport = NSView(frame: region)
        viewport.clipsToBounds = true
        viewport.addSubview(canvas)
        background.addSubview(viewport)

        let visible = screen.visibleFrame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
            .insetBy(dx: 10, dy: 10)
        let toolbar = makeToolbar(in: background, available: visible)
        if overlay.source != nil, let desktop {
            let updateRegion: (CGRect) -> Void = { [weak canvas, weak viewport] rect in
                viewport?.frame = rect
                canvas?.setFrameOrigin(CGPoint(x: -rect.minX, y: -rect.minY))
                toolbar.place(beside: rect)
            }
            let handles = CropFrameView(
                frame: bounds,
                region: region,
                imageSize: CGSize(width: desktop.width, height: desktop.height),
                avoidedRect: { toolbar.cards.frame },
                canMove: { [weak canvas] in canvas?.allowsCropMovement == true },
                onChange: updateRegion
            )
            background.addSubview(handles, positioned: .below, relativeTo: toolbar.cards)
            cropFrame = handles
            updateRegion(region)
        } else {
            let imageRegion = overlay.imageRegion
            let imageFrame = CGRect(x: imageRegion.minX, y: bounds.height - imageRegion.maxY,
                                    width: imageRegion.width, height: imageRegion.height)
            fixedRegion = imageFrame
            canvas.setFrameOrigin(CGPoint(x: imageFrame.minX - region.minX, y: imageFrame.minY - region.minY))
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
        let canScrollCapture = overlay?.source != nil
        let buttonCount = DrawingTool.allCases.count + 8 + (canScrollCapture ? 1 : 0)
        let gaps = CGFloat(buttonCount - 1) * primary.spacing
        let dividerSpace: CGFloat = canScrollCapture ? 1 + primary.spacing : 0
        let buttonWidth = min(30, floor((available.width - gaps - dividerSpace - 14) / CGFloat(buttonCount)))
        for (index, tool) in DrawingTool.allCases.enumerated() {
            let button = ToolbarButton()
            configureAction(button, image: tool.toolbarImage, label: { "\(tool.label)  ·  \(tool.shortcut.uppercased())" },
                            action: #selector(selectTool(_:)), width: buttonWidth)
            button.tag = index
            primary.addArrangedSubview(button)
            toolButtons.append(button)
        }
        if canScrollCapture {
            let button = ToolbarButton()
            configureAction(button, image: ToolbarIcon.scrollCapture.image,
                            label: { L10n.text("editor.scroll.shortcut", EditorActionShortcut.scrollCapture.label) },
                            action: #selector(beginScrollCapture), width: buttonWidth)
            primary.addArrangedSubview(button)
            primary.addArrangedSubview(divider())
        }
        configureAction(undoButton, image: ToolbarIcon.undo.image, label: { L10n.text("editor.undo") },
                        action: #selector(undo), width: buttonWidth)
        configureAction(redoButton, image: ToolbarIcon.redo.image, label: { L10n.text("editor.redo") },
                        action: #selector(redo), width: buttonWidth)
        primary.addArrangedSubview(undoButton)
        primary.addArrangedSubview(redoButton)
        let actions: [(ToolbarIcon, () -> String, Selector)] = [
            (.copy, { L10n.text("common.copy") }, #selector(copyImage)),
            (.save, { L10n.text("editor.savePNG") }, #selector(saveImage)),
            (.airDrop, { L10n.text("editor.airDrop.shortcut", EditorActionShortcut.airDrop.label) }, #selector(airDropImage)),
            (.pin, { L10n.text("editor.pin") }, #selector(pin)),
            (.close, { L10n.text("common.close") }, #selector(closeEditor)),
            (.complete, { L10n.text("editor.done") }, #selector(copyImage))
        ]
        for (icon, label, action) in actions {
            let button = ToolbarButton()
            configureAction(button, image: icon.image, label: label, action: action, width: buttonWidth)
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
        configureColorSwatch(colorSwatch, label: L10n.text("style.color")) { [weak self] color in
            self?.canvas.changeStyle { $0.color = color }
        }
        configureColorSwatch(shapeFillSwatch, label: L10n.text("style.fillColor")) { [weak self] color in
            self?.canvas.changeStyle { $0.shapeFillColor = color }
        }
        configureColorSwatch(decorationSwatch, label: L10n.text("style.decorationColor")) { [weak self] color in
            self?.canvas.changeStyle { $0.decorationColor = color }
        }
        configureColorSwatch(markerSwatch, label: L10n.text("style.markerColor")) { [weak self] color in
            self?.canvas.changeStyle { $0.markerColor = color }
        }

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

    private func configureAction(_ button: ToolbarButton, image: NSImage?, label: @escaping () -> String,
                                 action: Selector, width: CGFloat) {
        configure(button, image: image, label: label(), action: action, width: width)
        actionLabels.append((button, label))
    }

    private func configure(_ button: ToolbarButton, image: NSImage?, label: String, action: Selector, width: CGFloat) {
        button.configure(image: image, label: label, target: self, action: action, width: width)
    }

    private func refreshOptions() {
        let tool = currentTool
        let isEditing = canvas.selectedTool != nil
        for (index, button) in toolButtons.enumerated() {
            let active = DrawingTool.allCases[index] == tool
            button.isHighlightedTool = active
            button.setAccessibilityValue(active ? L10n.text("common.selected") : "")
        }
        colorPicker.deactivate()
        primarySlider = nil
        for view in options.arrangedSubviews {
            options.removeArrangedSubview(view)
            view.removeFromSuperview()
        }
        guard let tool, let style = canvas.activeStyle else {
            floatingToolbar?.showOptions(false)
            cropFrame?.needsDisplay = true
            return
        }
        let title = NSTextField(labelWithString: tool.label)
        title.font = .systemFont(ofSize: 12, weight: .semibold)
        title.textColor = isEditing ? .yuCapAccent : NSColor(white: 0.97, alpha: 1)
        options.addArrangedSubview(title)
        options.addArrangedSubview(divider())
        if tool.supportsShapeMode {
            addShapeOptions(for: tool, style: style)
        } else if tool.usesColor {
            let colorLabel = tool.usesText ? L10n.text("style.textColor") : L10n.text("style.color")
            colorSwatch.color = style.color
            colorSwatch.toolTip = colorLabel
            colorSwatch.setAccessibilityLabel(colorLabel)
            options.addArrangedSubview(colorSwatch)
        }
        if tool.usesText {
            addIconGroup([.plainText, .solidText, .borderText], labels: TextDecoration.allCases.map(\.label),
                         selection: TextDecoration.allCases.firstIndex(of: style.decoration),
                         label: L10n.text("style.textBackground"), action: #selector(changeDecoration(_:)))
            if style.decoration != .plain {
                decorationSwatch.color = style.decorationColor
                options.addArrangedSubview(decorationSwatch)
            }
        }
        if tool == .mosaic {
            addIconGroup([.mosaic, .blur], labels: MosaicMode.allCases.map(\.label),
                         selection: MosaicMode.allCases.firstIndex(of: style.mosaicMode),
                         label: L10n.text("style.mosaicMode"), action: #selector(changeMosaicMode(_:)))
        }
        if tool.supportsCurves {
            addIconGroup([.line, .curve], labels: [L10n.text("style.straight"), L10n.text("style.curve")],
                         selection: style.lineBend == 0 ? 0 : 1,
                         label: L10n.text("style.lineShape"), action: #selector(changeLineShape(_:)))
        }
        if let label = tool.sizeLabel, !tool.supportsShapeMode || style.shapeMode != .solid {
            if tool == .mosaic && style.mosaicMode == .blurred {
                addSlider(L10n.text("style.blurStrength"), value: style.blurStrength, range: ToolStyle.blurStrengthRange,
                          action: #selector(changeBlurStrength(_:)))
            } else {
                addSlider(label, value: style.size, range: tool.sizeRange, action: #selector(changeSize(_:)))
            }
        }
        if tool == .rectangle {
            addSlider(L10n.text("style.cornerRadius"), value: style.cornerRadius, range: ToolStyle.cornerRadiusRange,
                      action: #selector(changeCornerRadius(_:)))
        }
        if tool.usesOpacity {
            addSlider(tool == .focus ? L10n.text("style.maskOpacity") : L10n.text("style.opacity"), value: style.opacity, range: 10...85,
                      suffix: "%", action: #selector(changeOpacity(_:)))
        }
        if tool == .callout {
            options.addArrangedSubview(divider())
            addIconGroup([.markerDot, .markerRing, .markerDiamond, .markerCounter], labels: CalloutMarker.allCases.map(\.label),
                         selection: CalloutMarker.allCases.firstIndex(of: style.marker),
                         label: L10n.text("style.marker"), action: #selector(changeMarker(_:)))
            markerSwatch.color = style.markerColor
            options.addArrangedSubview(markerSwatch)
        }
        if isEditing {
            options.addArrangedSubview(divider())
            if tool.usesText {
                let edit = ToolbarButton()
                configure(edit, icon: .edit, label: L10n.text("editor.editText"), action: #selector(editText))
                options.addArrangedSubview(edit)
            }
            let delete = ToolbarButton()
            configure(delete, icon: .delete, label: L10n.text("editor.deleteAnnotation"), action: #selector(deleteAnnotation))
            options.addArrangedSubview(delete)
        }
        floatingToolbar?.showOptions(true)
        cropFrame?.needsDisplay = true
    }

    private func addShapeOptions(for tool: DrawingTool, style: ToolStyle) {
        let modes = ShapeMode.allCases
        addIconGroup(modes.map { $0.toolbarIcon(for: tool) }, labels: modes.map(\.label),
                     selection: modes.firstIndex(of: style.shapeMode), label: L10n.text("style.shape"),
                     action: #selector(changeShapeMode(_:)))

        if style.shapeMode != .outline {
            if style.shapeMode == .bordered {
                addOptionCaption(L10n.text("style.fill"))
            }
            shapeFillSwatch.color = style.shapeFillColor
            options.addArrangedSubview(shapeFillSwatch)
        }
        if style.shapeMode != .solid {
            if style.shapeMode == .bordered {
                addOptionCaption(L10n.text("style.border"))
            }
            colorSwatch.color = style.color
            colorSwatch.toolTip = L10n.text("style.borderColor")
            colorSwatch.setAccessibilityLabel(L10n.text("style.borderColor"))
            options.addArrangedSubview(colorSwatch)
        }
    }

    @objc private func changeShapeMode(_ sender: NSSegmentedControl) {
        guard ShapeMode.allCases.indices.contains(sender.selectedSegment) else { return }
        let mode = ShapeMode.allCases[sender.selectedSegment]
        canvas.changeStyle { $0.shapeMode = mode }
        refreshOptions()
        window?.makeFirstResponder(canvas)
    }

    private func addIconGroup(_ icons: [ToolbarIcon], labels: [String], selection: Int?, label: String, action: Selector) {
        let images = zip(icons, labels).map { icon, name in
            let image = icon.image.copy() as! NSImage
            image.accessibilityDescription = name
            return image
        }
        let control = ToolbarSegments(images: images, trackingMode: .selectOne, target: self, action: action)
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

    @objc private func changeLineShape(_ sender: NSSegmentedControl) {
        let isCurve = sender.selectedSegment == 1
        guard let style = canvas.activeStyle, isCurve != (style.lineBend != 0) else { return }
        canvas.changeStyle { $0.lineBend = isCurve ? ToolStyle.defaultLineBend : 0 }
        refreshOptions()
        window?.makeFirstResponder(canvas)
    }

    private func configureColorSwatch(_ swatch: ToolbarColorSwatch, label: String, onChange: @escaping (NSColor) -> Void) {
        swatch.toolTip = label
        swatch.setAccessibilityLabel(label)
        swatch.widthAnchor.constraint(equalToConstant: 24).isActive = true
        swatch.heightAnchor.constraint(equalToConstant: 24).isActive = true
        swatch.onClick = { [weak self] target in
            self?.colorPicker.toggle(for: target, onChange: onChange)
        }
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

    private func addSlider(_ label: String, value: CGFloat, range: ClosedRange<Double>,
                           suffix: String = "", action: Selector) {
        addOptionCaption(label)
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
        slider.toolTip = L10n.text("editor.scrollToAdjust", label)
        if primarySlider == nil { primarySlider = slider }
        slider.suffix = suffix
        slider.readout.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        slider.readout.textColor = NSColor(white: 0.91, alpha: 1)
        slider.readout.widthAnchor.constraint(equalToConstant: 29).isActive = true
        slider.refreshValue()
        options.addArrangedSubview(slider)
        options.addArrangedSubview(slider.readout)
    }

    private func addOptionCaption(_ label: String) {
        let caption = NSTextField(labelWithString: label)
        caption.font = .systemFont(ofSize: 11, weight: .medium)
        caption.textColor = NSColor(white: 0.76, alpha: 1)
        options.addArrangedSubview(caption)
    }

    @objc private func selectTool(_ sender: NSButton) {
        colorPicker.deactivate()
        let tool = DrawingTool.allCases[sender.tag]
        canvas.choose(canvas.tool == tool && canvas.selectedTool == nil ? nil : tool)
        window?.makeFirstResponder(canvas)
    }

    @objc private func changeSize(_ sender: StyleSlider) {
        canvas.changeStyle { $0.size = sender.doubleValue.rounded() }
        sender.refreshValue()
    }

    @objc private func changeBlurStrength(_ sender: StyleSlider) {
        canvas.changeStyle { $0.blurStrength = sender.doubleValue.rounded() }
        sender.refreshValue()
    }

    @objc private func changeCornerRadius(_ sender: StyleSlider) {
        canvas.changeStyle { $0.cornerRadius = sender.doubleValue.rounded() }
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

    @objc private func beginScrollCapture() {
        guard scrollCapture == nil, let overlay, let source = overlay.source, let cropFrame else { return }
        let crop = cropFrame.region.integral.intersection(cropFrame.bounds)
        let region = CGRect(x: crop.minX, y: cropFrame.bounds.height - crop.maxY,
                            width: crop.width, height: crop.height)
        let session = ScrollCapture(source: source, region: region) { [weak self] confirmed in
            guard let self else { return }
            self.scrollCapture = nil
            if let data = confirmed {
                self.complete(data)
            } else {
                NSApp.activate(ignoringOtherApps: true)
                self.showWindow(nil)
            }
        }
        scrollCapture = session
        colorPicker.closeAll()
        window?.orderOut(nil)
        overlay.desktopApp?.activate()
        session.start()
    }

    private func png() -> Data? {
        guard let image = canvas.output(crop: cropFrame?.region) else { return nil }
        return NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
    }

    private func complete(_ data: Data) {
        close()
        onOutput?(data, capturedAt)
    }

    @objc private func copyImage() {
        guard let data = png() else { showFailure(L10n.text("editor.imageFailed")); return }
        if copyPNGToClipboard(data) { complete(data) }
        else { showFailure(L10n.text("editor.copyFailed")) }
    }

    @objc private func saveImage() {
        guard let window else { return }
        colorPicker.closeAll()
        let folder = AppPreferences.saveFolder
        let template = AppPreferences.nameTemplate
        let hidesOverlay = overlay != nil
        if !AppPreferences.confirmSaveLocation {
            guard let data = png() else { showFailure(L10n.text("editor.imageFailed")); return }
            do {
                try template.writePNG(data, for: capturedAt, in: folder)
                complete(data)
            } catch {
                if hidesOverlay { window.orderOut(nil) }
                NSApp.presentError(error)
                if hidesOverlay { window.makeKeyAndOrderFront(nil) }
            }
            return
        }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.png]
        panel.directoryURL = folder
        panel.nameFieldStringValue = template.availablePNGName(for: capturedAt, in: folder)
        let completion: (NSApplication.ModalResponse) -> Void = { [weak self] response in
            panel.orderOut(nil)
            guard let self else { return }
            if response == .OK, let url = panel.url {
                if let data = self.png() {
                    do {
                        try data.write(to: url, options: .atomic)
                        self.complete(data)
                        return
                    } catch {
                        NSApp.presentError(error)
                    }
                } else {
                    self.showFailure(L10n.text("editor.imageFailed"))
                }
            }
            if hidesOverlay { self.window?.makeKeyAndOrderFront(nil) }
        }
        if hidesOverlay {
            // The floating capture overlay would cover a standalone save dialog.
            window.orderOut(nil)
            completion(panel.runModal())
        } else {
            panel.beginSheetModal(for: window, completionHandler: completion)
        }
    }

    @objc private func airDropImage() {
        guard let data = png() else { showFailure(L10n.text("editor.imageFailed")); return }
        colorPicker.deactivate()
        guard let service = NSSharingService(named: .sendViaAirDrop) else {
            showFailure(L10n.text("editor.airDrop.unavailable"))
            return
        }
        let tempRoot = FileManager.default.temporaryDirectory.appendingPathComponent("YCapture-AirDrop", isDirectory: true)
        let directory = tempRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let filename = AppPreferences.nameTemplate.baseName(for: capturedAt) + ".png"
        let fileURL = directory.appendingPathComponent(filename, isDirectory: false)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
        } catch {
            try? FileManager.default.removeItem(at: directory)
            NSApp.presentError(error)
            return
        }
        guard service.canPerform(withItems: [fileURL]) else {
            try? FileManager.default.removeItem(at: directory)
            showFailure(L10n.text("editor.airDrop.unavailable"))
            return
        }
        let session = AirDropShareSession(service: service, directory: directory, root: tempRoot)
        complete(data)
        NSApp.activate(ignoringOtherApps: true)
        session.start(with: fileURL)
    }

    @objc private func pin() {
        let crop = cropFrame?.region
        guard let preview = canvas.output(crop: crop), let document = canvas.document(crop: crop) else {
            showFailure(L10n.text("editor.imageFailed"))
            return
        }
        let screenFrame = (crop ?? fixedRegion).flatMap { window?.convertToScreen($0) }
        pinImage(PinSnapshot(document: document, preview: preview, screenFrame: screenFrame))
        close()
        if let onOutput, let data = NSBitmapImageRep(cgImage: preview).representation(using: .png, properties: [:]) {
            onOutput(data, capturedAt)
        }
    }

    private func showFailure(_ message: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: L10n.text("common.ok"))
        alert.runModal()
    }

    override func showWindow(_ sender: Any?) {
        super.showWindow(sender)
        window?.acceptsMouseMovedEvents = true
        window?.makeKeyAndOrderFront(nil)
        window?.makeFirstResponder(canvas)
    }

    override func close() {
        scrollCapture?.dismiss()
        scrollCapture = nil
        colorPicker.closeAll()
        super.close()
    }
}

@MainActor func copyPNGToClipboard(_ data: Data) -> Bool {
    let clipboard = NSPasteboard.general
    clipboard.clearContents()
    return clipboard.setData(data, forType: .png)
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
    let cards = ToolbarHoverView(frame: .zero)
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

final class ToolbarButton: PointingButton {
    private var tracking: NSTrackingArea?
    private var isHovered = false
    var isHighlightedTool = false { didSet { refreshAppearance() } }

    func configure(image: NSImage?, label: String, target: AnyObject, action: Selector, width: CGFloat) {
        self.image = image
        updateLabel(label)
        isBordered = false
        self.target = target
        self.action = action
        imagePosition = .imageOnly
        contentTintColor = .white
        heightAnchor.constraint(equalToConstant: 29).isActive = true
        widthAnchor.constraint(equalToConstant: width).isActive = true
        wantsLayer = true
    }

    func updateLabel(_ label: String) {
        title = image == nil ? label : ""
        toolTip = label
        setAccessibilityLabel(label)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        window?.styleMask.contains(.nonactivatingPanel) == true || super.acceptsFirstMouse(for: event)
    }

    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let activation: NSTrackingArea.Options = window?.styleMask.contains(.nonactivatingPanel) == true
            ? .activeAlways : .activeInActiveApp
        let updated = NSTrackingArea(rect: .zero, options: [activation, .mouseEnteredAndExited, .inVisibleRect, .cursorUpdate],
                                     owner: self, userInfo: nil)
        addTrackingArea(updated)
        tracking = updated
        super.updateTrackingAreas()
    }

    override func cursorUpdate(with event: NSEvent) {
        (isEnabled ? NSCursor.pointingHand : .arrow).set()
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

private final class ToolbarSegments: NSSegmentedControl {
    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: isEnabled ? .pointingHand : .arrow)
    }
}

private final class ToolbarColorSwatch: NSView, ToolbarClickTarget {
    override func resetCursorRects() { addCursorRect(visibleRect, cursor: .pointingHand) }

    var color: NSColor = .systemRed { didSet { needsDisplay = true } }
    var onClick: ((ToolbarColorSwatch) -> Void)?
    private var tracking: NSTrackingArea?
    private var isHovered = false

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(L10n.text("style.chooseColor"))
    }

    required init?(coder: NSCoder) { nil }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        if let tracking { removeTrackingArea(tracking) }
        let updated = NSTrackingArea(rect: .zero, options: [.activeInActiveApp, .mouseEnteredAndExited, .inVisibleRect],
                                     owner: self, userInfo: nil)
        addTrackingArea(updated)
        tracking = updated
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func mouseDown(with event: NSEvent) {
        onClick?(self)
    }

    override func accessibilityPerformPress() -> Bool {
        onClick?(self)
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            let halo = CGRect(x: bounds.midX - 11, y: bounds.midY - 11, width: 22, height: 22)
            NSColor.white.withAlphaComponent(0.14).setFill()
            NSBezierPath(ovalIn: halo).fill()
        }
        let rect = CGRect(x: bounds.midX - 8, y: bounds.midY - 8, width: 16, height: 16)
        let circle = NSBezierPath(ovalIn: rect)
        color.setFill()
        circle.fill()
        NSColor.white.withAlphaComponent(0.85).setStroke()
        circle.lineWidth = 1
        circle.stroke()
    }
}

@MainActor
private final class ToolbarColorPicker: NSObject {
    private var palette: NSView?
    private var dismissalMonitor: Any?
    private weak var activePaletteSwatch: ToolbarColorSwatch?
    private weak var activePanelSwatch: ToolbarColorSwatch?
    private var activePanelHandler: ((NSColor) -> Void)?
    private var panelOpenedByPicker = false

    deinit {
        if let dismissalMonitor { NSEvent.removeMonitor(dismissalMonitor) }
    }

    func toggle(for swatch: ToolbarColorSwatch, onChange: @escaping (NSColor) -> Void) {
        if activePaletteSwatch === swatch {
            closePalette()
            return
        }
        deactivate()
        guard let window = swatch.window, let content = window.contentView else { return }
        let view = ColorPaletteView(
            selectedColor: swatch.color,
            onSelect: { [weak self, weak swatch] picked in
                let resolved = Self.opaqueSRGB(picked)
                swatch?.color = resolved
                onChange(resolved)
                self?.closePalette()
            },
            onOpenMoreColors: { [weak self, weak swatch] in
                self?.closePalette()
                if let self, let swatch {
                    self.openColorPanel(for: swatch, onChange: onChange)
                }
            }
        )
        let host = NSHostingView(rootView: view)
        let anchor = swatch.convert(swatch.bounds, to: content)
        let visible = window.screen.map { screen in
            content.convert(window.convertFromScreen(screen.visibleFrame), from: nil)
        } ?? content.bounds
        let frame = Self.paletteFrame(size: host.fittingSize, beside: anchor,
                                      in: content.bounds.intersection(visible).insetBy(dx: 6, dy: 6))
        let card = NSVisualEffectView(frame: frame)
        card.appearance = NSAppearance(named: .darkAqua)
        card.material = .hudWindow
        card.blendingMode = .withinWindow
        card.state = .active
        card.wantsLayer = true
        card.layer?.cornerRadius = 12
        card.layer?.masksToBounds = true
        card.layer?.backgroundColor = NSColor(white: 0.10, alpha: 0.96).cgColor
        card.layer?.borderColor = NSColor.white.withAlphaComponent(0.19).cgColor
        card.layer?.borderWidth = 1
        host.frame = card.bounds
        card.addSubview(host)
        content.addSubview(card, positioned: .above, relativeTo: nil)
        palette = card
        activePaletteSwatch = swatch
        dismissalMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) {
            [weak self] event in
            guard let self, let palette = self.palette, let window = palette.window else { return event }
            if event.type == .keyDown {
                guard event.window === window, event.keyCode == 53 else { return event }
                self.closePalette()
                return nil
            }
            if event.window === window {
                let location = event.locationInWindow
                if palette.bounds.contains(palette.convert(location, from: nil)) { return event }
                if let swatch = self.activePaletteSwatch,
                   swatch.bounds.contains(swatch.convert(location, from: nil)) { return event }
            }
            self.closePalette()
            return event
        }
    }

    private static func paletteFrame(size: CGSize, beside anchor: CGRect, in available: CGRect) -> CGRect {
        let gap: CGFloat = 6
        let x = max(available.minX, min(anchor.midX - size.width / 2, available.maxX - size.width))
        let below = anchor.minY - size.height - gap
        let above = anchor.maxY + gap
        let y = below >= available.minY ? below : max(available.minY, min(above, available.maxY - size.height))
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    private func closePalette() {
        if let dismissalMonitor { NSEvent.removeMonitor(dismissalMonitor) }
        dismissalMonitor = nil
        palette?.removeFromSuperview()
        palette = nil
        activePaletteSwatch = nil
    }

    func deactivate() {
        closePalette()
        activePanelSwatch = nil
        activePanelHandler = nil
        if panelOpenedByPicker {
            let panel = NSColorPanel.shared
            panel.setTarget(nil)
            panel.setAction(nil)
        }
    }

    func closeAll() {
        let shouldClosePanel = panelOpenedByPicker
        deactivate()
        panelOpenedByPicker = false
        if shouldClosePanel {
            NSColorPanel.shared.orderOut(nil)
        }
    }

    private func openColorPanel(for swatch: ToolbarColorSwatch, onChange: @escaping (NSColor) -> Void) {
        let panel = NSColorPanel.shared
        panel.setTarget(nil)
        panel.setAction(nil)
        panel.showsAlpha = false
        panel.isContinuous = true
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        panel.color = swatch.color
        activePanelSwatch = swatch
        activePanelHandler = onChange
        panelOpenedByPicker = true
        panel.setTarget(self)
        panel.setAction(#selector(colorPanelChanged(_:)))
        if let window = swatch.window, let screen = window.screen {
            let anchor = window.convertToScreen(swatch.convert(swatch.bounds, to: nil))
            let frame = Self.paletteFrame(size: panel.frame.size, beside: anchor, in: screen.visibleFrame.insetBy(dx: 6, dy: 6))
            panel.setFrameOrigin(frame.origin)
        }
        panel.orderFront(nil)
    }

    @objc private func colorPanelChanged(_ sender: NSColorPanel) {
        guard let swatch = activePanelSwatch, let handler = activePanelHandler else { return }
        let resolved = Self.opaqueSRGB(sender.color)
        swatch.color = resolved
        handler(resolved)
    }

    private static func opaqueSRGB(_ color: NSColor) -> NSColor {
        guard let rgb = color.usingColorSpace(.sRGB) else { return color }
        return NSColor(srgbRed: rgb.redComponent, green: rgb.greenComponent, blue: rgb.blueComponent, alpha: 1)
    }
}

private struct ColorPaletteView: View {
    private static let palette: [NSColor] = [
        NSColor(srgbRed: 1.00, green: 0.23, blue: 0.19, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.58, blue: 0.00, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.80, blue: 0.00, alpha: 1),
        NSColor(srgbRed: 0.20, green: 0.78, blue: 0.35, alpha: 1),
        NSColor(srgbRed: 0.00, green: 0.78, blue: 0.75, alpha: 1),
        NSColor(srgbRed: 0.13, green: 0.54, blue: 0.93, alpha: 1),
        NSColor(srgbRed: 0.69, green: 0.32, blue: 0.87, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.18, blue: 0.33, alpha: 1),

        NSColor(srgbRed: 1.00, green: 0.54, blue: 0.50, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.76, blue: 0.44, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.91, blue: 0.52, alpha: 1),
        NSColor(srgbRed: 0.53, green: 0.90, blue: 0.62, alpha: 1),
        NSColor(srgbRed: 0.44, green: 0.87, blue: 0.96, alpha: 1),
        NSColor(srgbRed: 0.48, green: 0.73, blue: 0.99, alpha: 1),
        NSColor(srgbRed: 0.81, green: 0.61, blue: 0.96, alpha: 1),
        NSColor(srgbRed: 1.00, green: 0.55, blue: 0.72, alpha: 1),

        NSColor(srgbRed: 0.73, green: 0.11, blue: 0.11, alpha: 1),
        NSColor(srgbRed: 0.65, green: 0.35, blue: 0.08, alpha: 1),
        NSColor(srgbRed: 0.11, green: 0.49, blue: 0.22, alpha: 1),
        NSColor(srgbRed: 0.10, green: 0.31, blue: 0.68, alpha: 1),
        NSColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1),
        NSColor(srgbRed: 0.38, green: 0.40, blue: 0.44, alpha: 1),
        NSColor(srgbRed: 0.76, green: 0.78, blue: 0.81, alpha: 1),
        NSColor(srgbRed: 1.00, green: 1.00, blue: 1.00, alpha: 1)
    ]

    let selectedColor: NSColor
    let onSelect: (NSColor) -> Void
    let onOpenMoreColors: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(20), spacing: 7), count: 8), spacing: 7) {
                ForEach(Array(Self.palette.enumerated()), id: \.offset) { _, color in
                    let isSelected = matchesSelected(color)
                    Button {
                        onSelect(color)
                    } label: {
                        Circle()
                            .fill(Color(nsColor: color))
                            .frame(width: 18, height: 18)
                            .overlay(
                                Circle()
                                    .stroke(Color.white.opacity(isSelected ? 0.95 : 0.28), lineWidth: isSelected ? 1.8 : 0.75)
                            )
                            .padding(1)
                            .overlay(
                                Circle()
                                    .stroke(Color(nsColor: .yuCapAccent), lineWidth: isSelected ? 1.5 : 0)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            Divider()

            Button(L10n.text("style.moreColors"), action: onOpenMoreColors)
                .buttonStyle(.plain)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
        }
        .padding(12)
        .frame(width: 234)
    }

    private func matchesSelected(_ candidate: NSColor) -> Bool {
        guard let lhs = selectedColor.usingColorSpace(.sRGB),
              let rhs = candidate.usingColorSpace(.sRGB) else { return false }
        let distance = hypot(
            hypot(lhs.redComponent - rhs.redComponent, lhs.greenComponent - rhs.greenComponent),
            lhs.blueComponent - rhs.blueComponent
        )
        return distance < 0.04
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
    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: isEnabled ? .resizeLeftRight : .arrow)
    }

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
        let delta = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY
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
    var onMouseDown: (() -> Bool)?

    init(frame: CGRect, image: CGImage?) {
        self.image = image.map { NSImage(cgImage: $0, size: frame.size) }
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) { nil }

    override func mouseDown(with event: NSEvent) {
        if onMouseDown?() != true { super.mouseDown(with: event) }
    }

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

@MainActor
private final class AirDropShareSession: NSObject, NSSharingServiceDelegate {
    private static var active: Set<AirDropShareSession> = []
    private let service: NSSharingService
    private let directory: URL
    private let root: URL
    private var cleanupTask: Task<Void, Never>?

    init(service: NSSharingService, directory: URL, root: URL) {
        self.service = service
        self.directory = directory
        self.root = root
        super.init()
        service.delegate = self
    }

    func start(with fileURL: URL) {
        Self.pruneStaleDirectories(in: root, keeping: directory)
        Self.active.insert(self)
        cleanupTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(900))
            guard !Task.isCancelled else { return }
            self?.finish()
        }
        service.perform(withItems: [fileURL])
    }

    func sharingService(_ sharingService: NSSharingService, didShareItems items: [Any]) {
        finish()
    }

    func sharingService(_ sharingService: NSSharingService, didFailToShareItems items: [Any], error: Error) {
        finish()
        let nsError = error as NSError
        guard !(nsError.domain == NSCocoaErrorDomain && nsError.code == NSUserCancelledError) else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L10n.text("editor.airDrop.failed")
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: L10n.text("common.ok"))
        alert.runModal()
    }

    private func finish() {
        cleanupTask?.cancel()
        cleanupTask = nil
        service.delegate = nil
        try? FileManager.default.removeItem(at: directory)
        Self.active.remove(self)
    }

    private static func pruneStaleDirectories(in root: URL, keeping current: URL) {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        let cutoff = Date().addingTimeInterval(-3600)
        for entry in entries where entry != current {
            let values = try? entry.resourceValues(forKeys: [.contentModificationDateKey])
            if let modified = values?.contentModificationDate, modified < cutoff {
                try? FileManager.default.removeItem(at: entry)
            }
        }
    }
}
