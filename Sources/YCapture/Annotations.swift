import AppKit

enum DrawingTool: String, CaseIterable {
    case rectangle, ellipse, line, arrow, pen, highlight, text, number, callout, mosaic, focus

    var shortcut: String {
        switch self {
        case .arrow: "a"
        case .rectangle: "r"
        case .ellipse: "o"
        case .line: "l"
        case .pen: "p"
        case .highlight: "h"
        case .text: "t"
        case .number: "n"
        case .callout: "c"
        case .mosaic: "m"
        case .focus: "f"
        }
    }

    var label: String {
        switch self {
        case .arrow: L10n.text("tool.arrow")
        case .rectangle: L10n.text("tool.rectangle")
        case .ellipse: L10n.text("tool.ellipse")
        case .line: L10n.text("tool.line")
        case .pen: L10n.text("tool.pen")
        case .highlight: L10n.text("tool.highlight")
        case .text: L10n.text("common.text")
        case .number: L10n.text("tool.number")
        case .callout: L10n.text("tool.callout")
        case .mosaic: L10n.text("tool.mosaic")
        case .focus: L10n.text("tool.focus")
        }
    }

    var summary: String {
        switch self {
        case .rectangle: L10n.text("tool.rectangle.help")
        case .ellipse: L10n.text("tool.ellipse.help")
        case .line: L10n.text("tool.line.help")
        case .arrow: L10n.text("tool.arrow.help")
        case .pen: L10n.text("tool.pen.help")
        case .highlight: L10n.text("tool.highlight.help")
        case .text: L10n.text("tool.text.help")
        case .number: L10n.text("tool.number.help")
        case .callout: L10n.text("tool.callout.help")
        case .mosaic: L10n.text("tool.mosaic.help")
        case .focus: L10n.text("tool.focus.help")
        }
    }
}

struct Annotation: Equatable {
    let id = UUID()
    let tool: DrawingTool
    var style: ToolStyle
    var points: [CGPoint]
    var text = ""
    var textWidth: CGFloat?
}

struct ScreenshotDocument {
    let image: CGImage
    let annotations: [Annotation]
    let backingScale: CGFloat
}

final class AnnotationCanvas: NSView, NSTextViewDelegate {
    private let image: CGImage
    private let imageBounds: CGRect
    private let displayScale: CGFloat
    private let backingScale: CGFloat
    private(set) var tool: DrawingTool?
    private var style: ToolStyle?
    var onHistoryChange: (() -> Void)?
    var onSelectionChange: (() -> Void)?
    var onScrollAdjustment: ((NSEvent) -> Bool)?
    var onComplete: (() -> Void)?
    var onActionShortcut: ((EditorActionShortcut) -> Void)?
    private var annotations: [Annotation] = []
    private var undoStack: [[Annotation]] = []
    private var redoStack: [[Annotation]] = []
    private var selectedID: UUID?
    private var hoveredID: UUID?
    private var hoverTracking: NSTrackingArea?
    private var draft: Annotation?
    private var textEditor: NSTextView?
    private var textWidthHandle: TextWidthHandle?
    private var editingText: Annotation?
    private var calloutAnchor: CGPoint?
    private var calloutPreview: CGPoint?
    var isPlacingCallout: Bool { calloutAnchor != nil }
    private var drag: (id: UUID, start: CGPoint, handle: Int?)?
    private var beforeStyleDrag: [Annotation]?

    private var selectedIndex: Int? { annotations.firstIndex { $0.id == selectedID } }
    var selectedTool: DrawingTool? { selectedIndex.map { annotations[$0].tool } }
    var activeStyle: ToolStyle? { editingText?.style ?? selectedIndex.map { annotations[$0].style } ?? style }
    var isEditingText: Bool { textEditor != nil }
    var allowsCropMovement: Bool { tool == nil && annotations.isEmpty && !isEditingText }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    override var acceptsFirstResponder: Bool { true }

    init(image: CGImage, displayScale: CGFloat, backingScale: CGFloat, heightScale: CGFloat? = nil, annotations: [Annotation] = []) {
        self.image = image
        self.annotations = annotations
        self.displayScale = displayScale
        self.backingScale = backingScale
        imageBounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        super.init(frame: CGRect(x: 0, y: 0, width: CGFloat(image.width) * displayScale,
                                 height: CGFloat(image.height) * (heightScale ?? displayScale)))
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { nil }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        context.saveGState()
        context.scaleBy(x: displayScale, y: bounds.height / imageBounds.height)
        render(in: context, includeDraft: true)
        context.restoreGState()
        if !isEditingText {
            if let hoveredID, hoveredID != selectedID,
               let hovered = annotations.first(where: { $0.id == hoveredID }) {
                drawOutline(hovered, hovering: true)
            }
            if let index = selectedIndex {
                drawSelection(draft ?? annotations[index])
            }
        }
    }

    func output(crop region: CGRect? = nil) -> CGImage? {
        commitText()
        let pixels = pixelBounds(for: region)
        guard !pixels.isEmpty else { return nil }
        if annotations.isEmpty { return cropOriginal(to: pixels) }
        guard let context = makeBitmap(width: Int(pixels.width), height: Int(pixels.height)) else { return nil }
        context.translateBy(x: -pixels.minX, y: -pixels.minY)
        render(in: context)
        return context.makeImage()
    }

    func document(crop region: CGRect?) -> ScreenshotDocument? {
        commitText()
        let pixels = pixelBounds(for: region)
        guard let original = cropOriginal(to: pixels) else { return nil }
        let translated = annotations.map { annotation in
            var result = annotation
            result.points = annotation.points.map { CGPoint(x: $0.x - pixels.minX, y: $0.y - pixels.minY) }
            return result
        }
        return ScreenshotDocument(image: original, annotations: translated, backingScale: backingScale)
    }

    private func pixelBounds(for region: CGRect?) -> CGRect {
        region.map {
            CGRect(x: $0.minX / displayScale, y: $0.minY / heightScale,
                   width: $0.width / displayScale, height: $0.height / heightScale).integral.intersection(imageBounds)
        } ?? imageBounds
    }

    private func cropOriginal(to pixels: CGRect) -> CGImage? {
        guard !pixels.isEmpty else { return nil }
        if pixels == imageBounds { return image }
        let topDown = CGRect(x: pixels.minX, y: imageBounds.height - pixels.maxY,
                             width: pixels.width, height: pixels.height)
        return image.cropping(to: topDown)
    }

    private func render(in context: CGContext, includeDraft: Bool = false) {
        context.draw(image, in: imageBounds)
        var calloutCount = 0
        var editingCalloutNumber: Int?
        for annotation in annotations {
            if includeDraft, let editingText, annotation.id == editingText.id {
                if editingText.isNumberedCallout {
                    calloutCount += 1
                    editingCalloutNumber = calloutCount
                }
                continue
            }
            let item = includeDraft && annotation.id == draft?.id ? draft ?? annotation : annotation
            if item.isNumberedCallout { calloutCount += 1 }
            draw(item, in: context, calloutNumber: item.isNumberedCallout ? calloutCount : nil)
        }
        if includeDraft, drag == nil, let draft { draw(draft, in: context) }
        if includeDraft, let preview = editingPreview(), let textEditor {
            if preview.tool == .callout {
                preview.drawLeader(in: context, scale: backingScale, number: editingCalloutNumber ?? calloutCount + 1)
            }
            preview.drawLabel(in: context, scale: backingScale, includeText: textEditor.string.isEmpty)
            let bounds = preview.labelBounds(scale: backingScale).insetBy(dx: -2 * backingScale, dy: -2 * backingScale)
            let outline = CGPath(roundedRect: bounds, cornerWidth: 6 * backingScale, cornerHeight: 6 * backingScale, transform: nil)
            context.addPath(outline)
            context.setStrokeColor(NSColor.yuCapAccent.cgColor)
            context.setLineWidth(backingScale)
            context.strokePath()
        }
        if includeDraft, let anchor = calloutAnchor, let style {
            let end = calloutPreview ?? anchor
            let preview = Annotation(tool: .callout, style: style, points: [anchor, end])
            preview.drawLeader(in: context, scale: backingScale, number: calloutCount + 1, previewEnd: end)
        }
    }

    func choose(_ tool: DrawingTool?) {
        commitText()
        cancelCalloutPlacement()
        self.tool = tool
        style = tool.map { ToolStyle(tool: $0) }
        select(nil)
        window?.invalidateCursorRects(for: self)
    }

    func changeStyle(_ edit: (inout ToolStyle) -> Void) {
        if var annotation = editingText, let editor = textEditor {
            edit(&annotation.style)
            editingText = annotation
            if !annotations.contains(where: { $0.id == annotation.id }) {
                style = annotation.style
                annotation.style.save(for: annotation.tool)
            }
            applyTextStyle(to: editor, annotation: annotation)
            layoutTextEditor()
        } else if let index = selectedIndex {
            let before = annotations
            edit(&annotations[index].style)
            if beforeStyleDrag == nil { record(before) }
        } else if let tool, var style {
            edit(&style)
            style.save(for: tool)
            self.style = style
        }
        needsDisplay = true
    }

    func beginStyleDrag() {
        if selectedIndex != nil { beforeStyleDrag = annotations }
    }

    func endStyleDrag() {
        if let beforeStyleDrag { record(beforeStyleDrag) }
        beforeStyleDrag = nil
    }

    override func resetCursorRects() {
        addCursorRect(visibleRect, cursor: drawingCursor)
    }

    private var drawingCursor: NSCursor { tool == nil ? .arrow : (tool == .text ? .iBeam : .crosshair) }

    override func updateTrackingAreas() {
        if let hoverTracking { removeTrackingArea(hoverTracking) }
        let tracking = NSTrackingArea(rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeInKeyWindow, .inVisibleRect, .enabledDuringMouseDrag],
            owner: self, userInfo: nil)
        addTrackingArea(tracking)
        hoverTracking = tracking
        super.updateTrackingAreas()
    }

    override func mouseEntered(with event: NSEvent) { mouseMoved(with: event) }

    override func mouseMoved(with event: NSEvent) {
        guard draft == nil, drag == nil, !isEditingText,
              window?.contentView?.hitTest(event.locationInWindow) === self else {
            clearHover()
            return
        }
        if isPlacingCallout {
            calloutPreview = point(for: event)
            needsDisplay = true
            NSCursor.crosshair.set()
            return
        }
        let point = point(for: event)
        let forceDrawing = tool != nil && event.modifierFlags.contains(.option)
        let hover = forceDrawing ? nil : annotation(at: point)
        if hoveredID != hover?.id {
            hoveredID = hover?.id
            needsDisplay = true
        }
        let cursor: NSCursor
        if hover?.hitsCalloutMarker(at: point, tolerance: hitTolerance, scale: backingScale) == true {
            cursor = .openHand
        } else if !forceDrawing, let index = selectedIndex,
                  let handle = handleIndex(on: annotations[index], near: point) {
            cursor = editCursor(for: annotations[index], handle: handle, dragging: false)
        } else {
            cursor = hover == nil ? drawingCursor : .openHand
        }
        cursor.set()
    }

    override func mouseExited(with event: NSEvent) {
        clearHover()
        if isPlacingCallout {
            calloutPreview = nil
            needsDisplay = true
        }
    }

    private func clearHover() {
        if hoveredID != nil {
            hoveredID = nil
            needsDisplay = true
        }
    }

    private func annotation(at point: CGPoint) -> Annotation? {
        return annotations.last {
            $0.contains(point, tolerance: hitTolerance, scale: backingScale, includesInterior: false)
        } ?? annotations.last {
            // Outlines leave their interior available to every active drawing tool.
            !(tool != nil && $0.tool.supportsShapeMode && (tool == $0.tool || $0.style.shapeMode == .outline))
                && ($0.tool != .focus || $0.id == selectedID || tool == nil)
                && $0.contains(point, tolerance: hitTolerance, scale: backingScale, includesInterior: true)
        }
    }

    private var heightScale: CGFloat { bounds.height / imageBounds.height }
    private var selectionPadding: CGFloat { 4 / displayScale }
    private var hitTolerance: CGFloat { 6 / displayScale }

    private func point(for event: NSEvent) -> CGPoint {
        let point = convert(event.locationInWindow, from: nil)
        let viewport = visibleRect
        let x = max(viewport.minX, min(viewport.maxX, point.x))
        let y = max(viewport.minY, min(viewport.maxY, point.y))
        return CGPoint(x: x / displayScale, y: y / heightScale)
    }

    override func mouseDown(with event: NSEvent) {
        if editingText?.tool == .callout {
            _ = dismissOnBackgroundClick()
            return
        }
        let wasEditingText = isEditingText
        commitText()
        window?.makeFirstResponder(self)
        clearHover()
        let point = point(for: event)
        if let anchor = calloutAnchor, let style {
            cancelCalloutPlacement()
            startText(Annotation(tool: .callout, style: style, points: [anchor, point]))
            return
        }
        let forceDrawing = tool != nil && event.modifierFlags.contains(.option)
        if !forceDrawing {
            let hit = annotation(at: point)
            if let hit, hit.hitsCalloutMarker(at: point, tolerance: hitTolerance, scale: backingScale) {
                if selectedID != hit.id { select(hit.id) }
                drag = (hit.id, point, 0)
                NSCursor.closedHand.set()
                return
            }
            if event.clickCount == 2, let hit, hit.tool.usesText {
                select(hit.id)
                startText(hit)
                return
            }
            if let index = selectedIndex, let handle = handleIndex(on: annotations[index], near: point) {
                drag = (annotations[index].id, point, handle)
                editCursor(for: annotations[index], handle: handle, dragging: true).set()
                return
            }
            if let hit {
                select(hit.id)
                drag = (hit.id, point, nil)
                NSCursor.closedHand.set()
                return
            }
        }
        if let index = selectedIndex {
            let selected = annotations[index]
            let insideOutline = selected.tool.supportsShapeMode && selected.style.shapeMode == .outline
                && selected.contains(point, tolerance: hitTolerance, scale: backingScale, includesInterior: true)
            select(nil)
            if !forceDrawing, !insideOutline, tool?.supportsShapeMode != true { return }
        }
        // A background click that ends editing must not start another label.
        if wasEditingText && !forceDrawing { return }
        guard let tool, let style else { return }
        var annotation = Annotation(tool: tool, style: style, points: [point])
        switch tool {
        case .text: startText(annotation)
        case .callout:
            calloutAnchor = point
            calloutPreview = nil
            needsDisplay = true
        case .number:
            annotation.text = String(annotations.filter { $0.tool == .number }.count + 1)
            append(annotation)
        default: draft = annotation
        }
    }

    private func editCursor(for annotation: Annotation, handle: Int?, dragging: Bool) -> NSCursor {
        let move: NSCursor = dragging ? .closedHand : .openHand
        guard let handle else { return move }
        switch annotation.tool {
        case .line, .arrow:
            if handle == 2 { return .crosshair }
            guard let first = annotation.points.first, let last = annotation.points.last else { return move }
            return .resizeDirection(dx: last.x - first.x, dy: last.y - first.y)
        case .text: return handle == 0 ? move : .resizeLeftRight
        case .callout: return handle < 2 ? move : .resizeLeftRight
        case .number: return .resizeDirection(dx: 1, dy: -1)
        default:
            switch handle {
            case 1, 6: return .resizeUpDown
            case 3, 4: return .resizeLeftRight
            case 0, 7: return .resizeDirection(dx: 1, dy: 1)
            default: return .resizeDirection(dx: 1, dy: -1)
            }
        }
    }

    private func handleIndex(on annotation: Annotation, near point: CGPoint) -> Int? {
        let handles = annotation.handles(scale: backingScale, padding: selectionPadding)
        let reach = 8 / displayScale
        if annotation.tool == .callout {
            return handles.indices.dropFirst().first { distance(handles[$0], to: point) <= reach }
        }
        guard annotation.tool.supportsCurves else {
            return handles.firstIndex { distance($0, to: point) <= reach }
        }
        return handles.indices.min { distance(handles[$0], to: point) < distance(handles[$1], to: point) }
            .flatMap { distance(handles[$0], to: point) <= reach ? $0 : nil }
    }

    override func mouseDragged(with event: NSEvent) {
        var location = point(for: event)
        if let drag, let index = selectedIndex {
            editCursor(for: annotations[index], handle: drag.handle, dragging: true).set()
            var updated = annotations[index].edited(from: drag.start, to: location, handle: drag.handle, scale: backingScale)
            if updated.tool.usesText,
               drag.handle == updated.handles(scale: backingScale, padding: selectionPadding).count - 1 {
                let padding = updated.labelPadding(scale: backingScale)
                let available = max(1, visibleRect.maxX / displayScale - updated.textPosition.x - padding.width * 2)
                if let width = updated.textWidth { updated.textWidth = min(width, available) }
            }
            draft = updated
            needsDisplay = true
            return
        }
        guard var annotation = draft, let start = annotation.points.first else { return }
        if annotation.points.count == 1,
           hypot((location.x - start.x) * displayScale, (location.y - start.y) * heightScale) < 3 { return }
        if event.modifierFlags.contains(.shift), tool == .rectangle || tool == .ellipse {
            let dx = location.x - start.x
            let dy = location.y - start.y
            let size = min(abs(dx), abs(dy))
            location = CGPoint(x: start.x + (dx < 0 ? -size : size), y: start.y + (dy < 0 ? -size : size))
        }
        if annotation.tool == .pen || annotation.tool == .highlight {
            annotation.points.append(location)
        } else {
            annotation.points = [start, location]
        }
        draft = annotation
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        if let drag {
            if let draft, let index = selectedIndex, annotations[index].id == drag.id {
                let before = annotations
                annotations[index] = draft
                record(before)
                onSelectionChange?()
            }
            self.drag = nil
            draft = nil
            mouseMoved(with: event)
            needsDisplay = true
            return
        }
        guard let annotation = draft else { return }
        draft = nil
        let explicitDot = event.modifierFlags.contains(.option) && (annotation.tool == .pen || annotation.tool == .highlight)
        if annotation.points.count > 1 || explicitDot {
            append(annotation)
        } else {
            needsDisplay = true
        }
    }

    private func append(_ annotation: Annotation) {
        let before = annotations
        annotations.append(annotation)
        record(before)
    }

    func deleteSelection() {
        guard let index = selectedIndex, !isEditingText else { return }
        let before = annotations
        let removed = annotations.remove(at: index)
        if removed.tool == .number {
            var number = 0
            for index in annotations.indices where annotations[index].tool == .number {
                number += 1
                annotations[index].text = String(number)
            }
        }
        select(nil)
        record(before)
    }

    func editSelectionText() {
        guard let index = selectedIndex, annotations[index].tool.usesText else { return }
        startText(annotations[index])
    }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 51 where selectedIndex != nil, 117 where selectedIndex != nil:
            deleteSelection()
        case 36 where selectedTool?.usesText == true, 76 where selectedTool?.usesText == true:
            editSelectionText()
        case 36, 76:
            guard selectedIndex == nil, !isEditingText, !isPlacingCallout,
                  draft == nil, drag == nil,
                  event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty else {
                super.keyDown(with: event)
                return
            }
            if !event.isARepeat { onComplete?() }
        case 53 where isPlacingCallout:
            cancelCalloutPlacement()
        case 53 where selectedIndex != nil:
            select(nil)
        case 53 where tool != nil:
            choose(nil)
        default:
            let modifiers = event.modifierFlags.intersection([.command, .control, .option])
            guard modifiers.isEmpty, let key = event.charactersIgnoringModifiers?.lowercased() else {
                super.keyDown(with: event)
                return
            }
            if key == "v" {
                choose(nil)
            } else if let tool = DrawingTool.allCases.first(where: { $0.shortcut == key }) {
                choose(tool)
            } else if let shortcut = EditorActionShortcut(rawValue: key), let onActionShortcut {
                if !event.isARepeat { onActionShortcut(shortcut) }
            } else {
                super.keyDown(with: event)
            }
        }
    }

    func undo() {
        if isPlacingCallout { cancelCalloutPlacement(); return }
        commitText()
        guard let before = undoStack.popLast() else { return }
        redoStack.append(annotations)
        restore(before)
    }

    func redo() {
        commitText()
        guard let after = redoStack.popLast() else { return }
        undoStack.append(annotations)
        restore(after)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard !isEditingText, event.charactersIgnoringModifiers?.lowercased() == "z" else {
            return super.performKeyEquivalent(with: event)
        }
        if flags == .command { undo(); return true }
        if flags == [.command, .shift] { redo(); return true }
        return super.performKeyEquivalent(with: event)
    }

    private func select(_ id: UUID?) {
        selectedID = id
        clearHover()
        needsDisplay = true
        onSelectionChange?()
    }

    private func record(_ before: [Annotation]) {
        guard annotations != before else { return }
        undoStack.append(before)
        redoStack.removeAll()
        needsDisplay = true
        onHistoryChange?()
    }

    private func restore(_ state: [Annotation]) {
        annotations = state
        if selectedIndex == nil { selectedID = nil }
        needsDisplay = true
        onSelectionChange?()
        onHistoryChange?()
    }

    private func cancelCalloutPlacement() {
        guard calloutAnchor != nil else { return }
        calloutAnchor = nil
        calloutPreview = nil
        needsDisplay = true
    }

    private func startText(_ annotation: Annotation) {
        commitText()
        editingText = annotation
        let editor = NSTextView(frame: .zero)
        editor.isRichText = false
        editor.importsGraphics = false
        editor.allowsUndo = true
        editor.drawsBackground = false
        editor.focusRingType = .none
        editor.textContainerInset = .zero
        editor.isHorizontallyResizable = false
        editor.isVerticallyResizable = false
        if let manager = editor.layoutManager, let container = editor.textContainer {
            container.widthTracksTextView = false
            LabelTextLayout.configure(manager, container: container)
        }
        editor.string = annotation.text
        editor.delegate = self
        applyTextStyle(to: editor, annotation: annotation)
        addSubview(editor)
        textEditor = editor
        let handle = TextWidthHandle { [weak self] delta in self?.resizeEditingLabel(by: delta) }
        addSubview(handle)
        textWidthHandle = handle
        layoutTextEditor()
        window?.makeFirstResponder(editor)
        if !annotation.text.isEmpty { editor.selectAll(nil) }
    }

    private func applyTextStyle(to editor: NSTextView, annotation: Annotation) {
        let font = annotation.labelFont(scale: backingScale)
        let attributes = LabelTextLayout.attributes(font: font, color: annotation.style.color)
        editor.textStorage?.setAttributes(attributes, range: NSRange(location: 0, length: (editor.string as NSString).length))
        editor.typingAttributes = attributes
        editor.insertionPointColor = .yuCapAccent
    }

    private func editingPreview() -> Annotation? {
        guard var preview = editingText, let editor = textEditor else { return nil }
        preview.text = editor.string.isEmpty ? L10n.text("editor.text.placeholder") : editor.string
        constrainLabelWidth(&preview)
        if editor.string.isEmpty {
            preview.style.color = preview.style.color.withAlphaComponent(0.55)
        }
        return preview
    }

    func refreshLocalization() {
        textWidthHandle?.toolTip = L10n.text("editor.text.resize")
        if textEditor != nil { layoutTextEditor() }
        needsDisplay = true
    }

    private func constrainLabelWidth(_ annotation: inout Annotation) {
        let padding = annotation.labelPadding(scale: backingScale)
        let available = max(1, visibleRect.maxX / displayScale - annotation.textPosition.x - padding.width * 2)
        if annotation.textWidth == nil && annotation.textLayout(scale: backingScale).size.width > available {
            annotation.textWidth = available
        }
    }

    private func layoutTextEditor() {
        guard let preview = editingPreview(), let editor = textEditor else { return }
        let text = preview.textLayout(scale: backingScale)
        let padding = preview.labelPadding(scale: backingScale)
        let box = preview.labelBounds(scale: backingScale)
        let x = (box.minX + padding.width) * displayScale
        let top = (box.maxY - padding.height - text.verticalOffset) * heightScale
        // Lay out editable glyphs in the same units as the rendered annotation, then scale the view.
        let editorSize = CGSize(width: text.size.width, height: text.size.height + 4 / heightScale)
        let frameSize = CGSize(width: editorSize.width * displayScale, height: editorSize.height * heightScale)
        editor.frame = CGRect(x: x, y: top - frameSize.height, width: frameSize.width, height: frameSize.height)
        editor.setBoundsSize(editorSize)
        editor.textContainer?.size = text.container.size
        textWidthHandle?.frame = CGRect(x: box.maxX * displayScale - 4, y: box.midY * heightScale - 7, width: 8, height: 14)
        needsDisplay = true
    }

    private func resizeEditingLabel(by delta: CGFloat) {
        guard let preview = editingPreview(), var annotation = editingText else { return }
        let padding = annotation.labelPadding(scale: backingScale)
        let available = max(1, visibleRect.maxX / displayScale - annotation.textPosition.x - padding.width * 2)
        let width = preview.textLayout(scale: backingScale).size.width + delta / displayScale
        annotation.textWidth = min(available, max(20 * backingScale, width))
        editingText = annotation
        layoutTextEditor()
    }

    func textDidChange(_ notification: Notification) {
        if let editor = textEditor, let editingText, !editor.hasMarkedText() {
            // AppKit may carry the previous character's fallback font into newly inserted text.
            applyTextStyle(to: editor, annotation: editingText)
        }
        layoutTextEditor()
    }

    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(insertNewline(_:)):
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true { return false }
            let callout = editingText?.tool == .callout ? editingText?.id : nil
            commitText()
            if let callout, annotations.contains(where: { $0.id == callout }) { select(callout) }
        case #selector(cancelOperation(_:)):
            closeTextEditor()
        default:
            return false
        }
        return true
    }

    func dismissOnBackgroundClick() -> Bool {
        guard isEditingText || selectedIndex != nil || tool != nil else { return false }
        commitText()
        cancelCalloutPlacement()
        if selectedIndex != nil { select(nil) }
        return true
    }

    func commitText() {
        guard let editor = textEditor, var annotation = editingText else { return }
        annotation.text = editor.string.trimmingCharacters(in: .whitespacesAndNewlines)
        constrainLabelWidth(&annotation)
        closeTextEditor()
        guard !annotation.text.isEmpty else { return }
        if let index = annotations.firstIndex(where: { $0.id == annotation.id }) {
            let before = annotations
            annotations[index] = annotation
            record(before)
        } else { append(annotation) }
    }

    private func closeTextEditor() {
        let editor = textEditor
        textEditor = nil
        editingText = nil
        window?.makeFirstResponder(self)
        editor?.removeFromSuperview()
        textWidthHandle?.removeFromSuperview()
        textWidthHandle = nil
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        if onScrollAdjustment?(event) != true { super.scrollWheel(with: event) }
    }

    private func drawOutline(_ annotation: Annotation, hovering: Bool) {
        let content = annotation.tool == .callout ? annotation.labelBounds(scale: backingScale) : annotation.bounds(scale: backingScale)
        let box = content.insetBy(dx: -selectionPadding, dy: -selectionPadding)
        let outline = CGRect(x: box.minX * displayScale, y: box.minY * heightScale,
                             width: box.width * displayScale, height: box.height * heightScale)
        let path = NSBezierPath(roundedRect: outline, xRadius: 3, yRadius: 3)
        if hovering {
            NSColor.yuCapAccent.withAlphaComponent(0.09).setFill()
            path.fill()
        }
        let dashes: [CGFloat] = hovering ? [2, 2] : [3, 3]
        path.setLineDash(dashes, count: dashes.count, phase: 0)
        path.lineWidth = 1
        NSColor.yuCapAccent.setStroke()
        path.stroke()
    }

    private func drawSelection(_ annotation: Annotation) {
        if !annotation.tool.supportsCurves { drawOutline(annotation, hovering: false) }
        let accent = NSColor.yuCapAccent
        let handles = annotation.handles(scale: backingScale, padding: selectionPadding)
        for (index, point) in handles.enumerated() {
            if annotation.tool == .callout && index == 0 {
                guard !annotation.labelBounds(scale: backingScale).contains(point) else { continue }
                let radius = annotation.calloutMarkerRadius(scale: backingScale)
                let ring = CGRect(x: (point.x - radius) * displayScale, y: (point.y - radius) * heightScale,
                                  width: radius * 2 * displayScale, height: radius * 2 * heightScale)
                    .insetBy(dx: -2, dy: -2)
                accent.setStroke()
                NSBezierPath(ovalIn: ring).stroke()
                continue
            }
            let spot = CGRect(x: point.x * displayScale - 3.5, y: point.y * heightScale - 3.5, width: 7, height: 7)
            let handle: NSBezierPath
            if annotation.tool.supportsCurves && index == 2 {
                handle = NSBezierPath()
                handle.move(to: CGPoint(x: spot.midX, y: spot.minY))
                handle.line(to: CGPoint(x: spot.maxX, y: spot.midY))
                handle.line(to: CGPoint(x: spot.midX, y: spot.maxY))
                handle.line(to: CGPoint(x: spot.minX, y: spot.midY))
                handle.close()
            } else {
                handle = NSBezierPath(roundedRect: spot, xRadius: 2, yRadius: 2)
            }
            NSColor.white.setFill()
            handle.fill()
            accent.setStroke()
            handle.lineWidth = 1.5
            handle.stroke()
        }
    }

    private func draw(_ annotation: Annotation, in context: CGContext, calloutNumber: Int? = nil) {
        guard let first = annotation.points.first, let last = annotation.points.last else { return }
        let rect = rectBetween(first, last)
        let width = annotation.style.size * backingScale
        let color = annotation.style.color.usingColorSpace(.sRGB) ?? annotation.style.color
        let opacity = annotation.style.opacity / 100
        context.saveGState()
        defer { context.restoreGState() }
        context.setStrokeColor(color.cgColor)
        context.setFillColor(color.cgColor)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        switch annotation.tool {
        case .rectangle, .ellipse:
            if annotation.tool == .rectangle {
                context.addPath(annotation.rectanglePath(scale: backingScale))
            } else {
                context.addEllipse(in: rect)
            }
            switch annotation.style.shapeMode {
            case .outline:
                context.strokePath()
            case .solid, .bordered:
                let fill = annotation.style.shapeFillColor
                context.setFillColor((fill.usingColorSpace(.sRGB) ?? fill).cgColor)
                context.drawPath(using: annotation.style.shapeMode == .solid ? .fill : .fillStroke)
            }
        case .line, .arrow:
            context.addPath(annotation.linePath(scale: backingScale))
            context.strokePath()
        case .pen, .highlight:
            let lineWidth = width
            context.setLineWidth(lineWidth)
            if annotation.tool == .highlight {
                context.setStrokeColor(color.withAlphaComponent(opacity).cgColor)
                context.setFillColor(color.withAlphaComponent(opacity).cgColor)
            }
            if annotation.points.count == 1 {
                context.fillEllipse(in: CGRect(x: first.x - lineWidth / 2, y: first.y - lineWidth / 2,
                                               width: lineWidth, height: lineWidth))
            } else {
                context.addLines(between: annotation.points)
                context.strokePath()
            }
        case .number:
            let radius = width / 2
            drawNumberBadge(annotation.text, at: first, radius: radius, fontSize: radius * 1.15, color: color, in: context)
        case .text, .callout:
            if annotation.tool == .callout {
                annotation.drawLeader(in: context, scale: backingScale, number: calloutNumber)
            }
            annotation.drawLabel(in: context, scale: backingScale)
        case .focus:
            guard !rect.isEmpty else { return }
            context.addRect(imageBounds)
            context.addRect(rect)
            context.setFillColor(NSColor.black.withAlphaComponent(opacity).cgColor)
            context.fillPath(using: .evenOdd)
        case .mosaic:
            let mode = annotation.style.mosaicMode
            let size = mode == .blurred ? annotation.style.blurStrength * backingScale : width
            drawMosaic(rect, from: image, mode: mode, size: size, in: context)
        }
    }
}

private final class TextWidthHandle: NSView {
    private let resize: (CGFloat) -> Void
    private var lastX: CGFloat = 0

    init(resize: @escaping (CGFloat) -> Void) {
        self.resize = resize
        super.init(frame: .zero)
        toolTip = L10n.text("editor.text.resize")
    }

    required init?(coder: NSCoder) { nil }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .resizeLeftRight) }

    override func draw(_ dirtyRect: NSRect) {
        let grip = NSBezierPath(roundedRect: bounds.insetBy(dx: 1.5, dy: 1), xRadius: 2.5, yRadius: 2.5)
        NSColor.yuCapAccent.setFill()
        grip.fill()
        NSColor.white.setStroke()
        grip.lineWidth = 1.2
        grip.stroke()
    }

    override func mouseDown(with event: NSEvent) { lastX = event.locationInWindow.x }

    override func mouseDragged(with event: NSEvent) {
        let x = event.locationInWindow.x
        resize(x - lastX)
        lastX = x
    }
}
