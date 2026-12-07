import AppKit
import CoreText

struct LabelTextLayout {
    let storage: NSTextStorage
    let manager: NSLayoutManager
    let container: NSTextContainer
    let glyphs: NSRange
    let size: CGSize
    let verticalOffset: CGFloat

    static func attributes(font: NSFont, color: NSColor) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        return [.font: font, .foregroundColor: color, .paragraphStyle: paragraph]
    }

    static func configure(_ manager: NSLayoutManager, container: NSTextContainer) {
        manager.usesFontLeading = false
        container.lineFragmentPadding = 0
        container.lineBreakMode = .byWordWrapping
    }

    init(text: String, font: NSFont, color: NSColor, width: CGFloat?) {
        let attributes = Self.attributes(font: font, color: color)
        let natural = text.components(separatedBy: .newlines).map {
            ($0 as NSString).size(withAttributes: attributes).width
        }.max() ?? 0
        let width = max(1, width ?? ceil(natural + 0.5))
        storage = NSTextStorage(string: text, attributes: attributes)
        manager = NSLayoutManager()
        container = NSTextContainer(containerSize: CGSize(width: width, height: .greatestFiniteMagnitude))
        Self.configure(manager, container: container)
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        glyphs = manager.glyphRange(for: container)
        let height = max(font.ascender - font.descender, manager.usedRect(for: container).maxY)
        size = CGSize(width: width, height: height)
        let layoutManager = manager
        var inkTop = CGFloat.infinity
        var inkBottom = -CGFloat.infinity
        let chars = text as NSString
        manager.enumerateLineFragments(forGlyphRange: glyphs) { fragment, _, _, glyphRange, _ in
            let range = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
            let lineText = chars.substring(with: range).trimmingCharacters(in: .newlines)
            let ink = CTLineGetBoundsWithOptions(textLine(lineText, size: font.pointSize, color: color), .useGlyphPathBounds)
            guard !ink.isEmpty else { return }
            let baseline = fragment.minY + layoutManager.location(forGlyphAt: glyphRange.location).y
            inkTop = min(inkTop, baseline - ink.maxY)
            inkBottom = max(inkBottom, baseline - ink.minY)
        }
        verticalOffset = inkTop.isFinite ? (height - inkTop - inkBottom) / 2 : 0
    }

    func draw(in context: CGContext, origin: CGPoint) {
        context.saveGState()
        context.translateBy(x: origin.x, y: origin.y - verticalOffset)
        context.scaleBy(x: 1, y: -1)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        manager.drawGlyphs(forGlyphRange: glyphs, at: .zero)
        NSGraphicsContext.restoreGraphicsState()
        context.restoreGState()
    }
}
