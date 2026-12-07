import AppKit
import CoreText

extension Annotation {
    func drawLabel(in context: CGContext, scale: CGFloat, includeText: Bool = true) {
        let box = labelBounds(scale: scale)
        let padding = labelPadding(scale: scale)
        if style.decoration != .plain {
            context.addPath(labelPath(scale: scale))
            if style.decoration == .solid {
                context.setFillColor(style.decorationColor.cgColor)
                context.fillPath()
            } else {
                context.setStrokeColor(style.decorationColor.cgColor)
                context.setLineWidth(1.5 * scale)
                context.strokePath()
            }
        }
        guard includeText else { return }
        textLayout(scale: scale).draw(in: context, origin: CGPoint(x: box.minX + padding.width, y: box.maxY - padding.height))
    }

    func drawLeader(in context: CGContext, scale: CGFloat, previewEnd: CGPoint? = nil) {
        let anchor = points[0]
        let end = previewEnd ?? leaderEnd(scale: scale)
        context.saveGState()
        defer { context.restoreGState() }
        context.setStrokeColor(style.markerColor.cgColor)
        context.setFillColor(style.markerColor.cgColor)
        context.setLineCap(.round)
        context.setLineWidth(1.5 * scale)
        context.move(to: anchor)
        context.addLine(to: end)
        context.strokePath()
        let radius = 4 * scale
        let disk = CGRect(x: anchor.x - radius, y: anchor.y - radius, width: radius * 2, height: radius * 2)
        switch style.marker {
        case .dot: context.fillEllipse(in: disk)
        case .ring:
            context.setFillColor(NSColor.white.cgColor)
            context.fillEllipse(in: disk)
            context.strokeEllipse(in: disk)
        case .diamond:
            context.addLines(between: [CGPoint(x: anchor.x, y: disk.maxY), CGPoint(x: disk.maxX, y: anchor.y),
                                       CGPoint(x: anchor.x, y: disk.minY), CGPoint(x: disk.minX, y: anchor.y)])
            context.closePath()
            context.fillPath()
        }
    }
}
