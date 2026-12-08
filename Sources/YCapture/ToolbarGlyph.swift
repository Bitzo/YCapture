import AppKit

enum ToolbarIcon: String, CaseIterable {
    case rectangle, ellipse, line, arrow, pen, highlight, text, number, callout, mosaic, focus
    case solidRectangle, borderedRectangle, solidEllipse, borderedEllipse
    case scrollCapture, scrollHorizontal, back, undo, redo, copy, save, airDrop, pin, close, complete, edit, delete
    case plainText, solidText, borderText, markerDot, markerRing, markerDiamond, markerCounter, blur, curve

    private static let images = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.makeImage()) })

    var image: NSImage { Self.images[self]! }

    private func makeImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            let path = NSBezierPath()
            path.lineWidth = 1.45
            path.lineCapStyle = .round
            path.lineJoinStyle = .round
            func trace(_ points: CGPoint..., closes: Bool = false) {
                guard let first = points.first else { return }
                path.move(to: first)
                for point in points.dropFirst() { path.line(to: point) }
                if closes { path.close() }
            }
            func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, radius: CGFloat = 2) {
                path.appendRoundedRect(CGRect(x: x, y: y, width: w, height: h), xRadius: radius, yRadius: radius)
            }
            func circle(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) {
                path.appendOval(in: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
            }
            func dot(_ x: CGFloat, _ y: CGFloat, _ radius: CGFloat) {
                NSBezierPath(ovalIn: CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)).fill()
            }
            let p: (CGFloat, CGFloat) -> CGPoint = { CGPoint(x: $0, y: $1) }
            switch self {
            case .rectangle, .solidRectangle, .borderedRectangle:
                rect(2.5, 3.5, 13, 11, radius: 2.8)
                if self == .solidRectangle {
                    path.fill()
                    path.removeAllPoints()
                } else if self == .borderedRectangle {
                    NSBezierPath(roundedRect: CGRect(x: 5.4, y: 6.2, width: 7.2, height: 5.6),
                                 xRadius: 1.2, yRadius: 1.2).fill()
                }
            case .ellipse, .solidEllipse, .borderedEllipse:
                circle(9, 9, 6.2)
                if self == .solidEllipse {
                    path.fill()
                    path.removeAllPoints()
                } else if self == .borderedEllipse {
                    dot(9, 9, 3.3)
                }
            case .line:
                trace(p(3.5, 4), p(14.5, 14))
                dot(3.5, 4, 1.15)
                dot(14.5, 14, 1.15)
            case .curve:
                path.move(to: p(3.5, 4))
                path.curve(to: p(14.5, 8), controlPoint1: p(3.7, 13.7), controlPoint2: p(11, 15.2))
                dot(3.5, 4, 1.15)
                dot(14.5, 8, 1.15)
            case .arrow:
                trace(p(3.5, 4), p(14, 14))
                trace(p(8.5, 14), p(14, 14), p(14, 8.5))
            case .pen:
                path.move(to: p(2.5, 5))
                path.curve(to: p(10.7, 13), controlPoint1: p(6, 7.5), controlPoint2: p(8, 14.7))
                path.curve(to: p(9.9, 5), controlPoint1: p(13, 11.5), controlPoint2: p(7.2, 4))
                path.curve(to: p(15.5, 8.2), controlPoint1: p(11.7, 5.7), controlPoint2: p(13, 7.5))
            case .highlight:
                trace(p(5, 6.3), p(6.3, 10.2), p(11.9, 15.5), p(15.2, 12.1),
                      p(9.6, 6.8), p(5, 6.3), closes: true)
                trace(p(6.3, 10.2), p(9.6, 6.8))
                trace(p(3, 3), p(12.5, 3))
            case .text:
                drawGlyphText("Aa", size: 12.4)
            case .number:
                circle(9, 9, 6.4)
                trace(p(7.7, 10.5), p(9.2, 11.7), p(9.2, 6.6))
            case .callout:
                path.move(to: p(4.5, 14.8))
                path.line(to: p(13.5, 14.8))
                path.curve(to: p(15.6, 12.7), controlPoint1: p(14.7, 14.8), controlPoint2: p(15.6, 13.9))
                path.line(to: p(15.6, 7.5))
                path.curve(to: p(13.5, 5.4), controlPoint1: p(15.6, 6.3), controlPoint2: p(14.7, 5.4))
                path.line(to: p(8.6, 5.4))
                path.line(to: p(5.3, 2.8))
                path.line(to: p(5.3, 5.4))
                path.line(to: p(4.5, 5.4))
                path.curve(to: p(2.4, 7.5), controlPoint1: p(3.3, 5.4), controlPoint2: p(2.4, 6.3))
                path.line(to: p(2.4, 12.7))
                path.curve(to: p(4.5, 14.8), controlPoint1: p(2.4, 13.9), controlPoint2: p(3.3, 14.8))
                path.close()
                trace(p(5.5, 11.6), p(12.5, 11.6))
                trace(p(5.5, 8.8), p(10.4, 8.8))
            case .mosaic:
                for row in 0..<3 {
                    for col in 0..<3 where (row + col).isMultiple(of: 2) {
                        let block = CGRect(x: 2.6 + CGFloat(col) * 4.25, y: 2.6 + CGFloat(row) * 4.25,
                                           width: 4.15, height: 4.15)
                        NSBezierPath(roundedRect: block, xRadius: 0.75, yRadius: 0.75).fill()
                    }
                }
            case .focus:
                let outer = CGRect(x: 2.8, y: 2.8, width: 12.4, height: 12.4)
                let center = CGRect(x: 6.2, y: 6.2, width: 5.6, height: 5.6)
                if let context = NSGraphicsContext.current?.cgContext {
                    context.saveGState()
                    context.addPath(CGPath(roundedRect: outer, cornerWidth: 2.1, cornerHeight: 2.1, transform: nil))
                    context.addRect(center)
                    context.clip(using: .evenOdd)
                    context.setLineWidth(0.85)
                    for x in stride(from: CGFloat(-9), through: 14, by: 2.8) {
                        context.move(to: p(x, 2.8))
                        context.addLine(to: p(x + 13, 15.8))
                    }
                    context.strokePath()
                    context.restoreGState()
                }
                rect(outer.minX, outer.minY, outer.width, outer.height, radius: 2.1)
                rect(center.minX, center.minY, center.width, center.height, radius: 0.65)
            case .scrollCapture, .scrollHorizontal:
                if self == .scrollHorizontal {
                    let turn = AffineTransform(m11: 0, m12: 1, m21: -1, m22: 0, tX: 18, tY: 0)
                    (turn as NSAffineTransform).concat()
                }
                rect(3.5, 2.5, 11, 13, radius: 2.2)
                trace(p(6.5, 12), p(9, 9.5), p(11.5, 12))
                trace(p(6.5, 8), p(9, 5.5), p(11.5, 8))
            case .back:
                trace(p(14.5, 9), p(3.5, 9))
                trace(p(8, 13.5), p(3.5, 9), p(8, 4.5))
            case .undo, .redo:
                if self == .redo {
                    let flip = AffineTransform(m11: -1, m12: 0, m21: 0, m22: 1, tX: 18, tY: 0)
                    (flip as NSAffineTransform).concat()
                }
                trace(p(6.4, 13.8), p(3.3, 10.6), p(6.4, 7.4))
                trace(p(3.3, 10.6), p(11.1, 10.6))
                path.curve(to: p(11.1, 4.2), controlPoint1: p(16.3, 10.6), controlPoint2: p(16.3, 4.2))
                path.line(to: p(8, 4.2))
            case .copy:
                rect(3, 2.7, 8.6, 9.4, radius: 2)
                path.move(to: p(6.4, 13.4))
                path.curve(to: p(8.2, 15.5), controlPoint1: p(6.4, 14.5), controlPoint2: p(7, 15.5))
                path.line(to: p(13, 15.5))
                path.curve(to: p(15.1, 13.5), controlPoint1: p(14.1, 15.5), controlPoint2: p(15.1, 14.6))
                path.line(to: p(15.1, 8.1))
                path.curve(to: p(13.4, 6.1), controlPoint1: p(15.1, 6.9), controlPoint2: p(14.5, 6.1))
            case .save:
                trace(p(3.4, 7.4), p(3.4, 3.5), p(14.6, 3.5), p(14.6, 7.4))
                trace(p(9, 15.2), p(9, 6.5))
                trace(p(6.1, 9.4), p(9, 6.5), p(11.9, 9.4))
            case .airDrop:
                dot(9, 9.2, 1.25)
                for radius in [3.7, 6.4] as [CGFloat] {
                    let arc = NSBezierPath()
                    arc.lineWidth = 1.45
                    arc.lineCapStyle = .round
                    arc.appendArc(withCenter: p(9, 9.2), radius: radius, startAngle: -50, endAngle: 230, clockwise: false)
                    arc.stroke()
                }
            case .pin:
                trace(p(6, 14.8), p(12, 14.8), p(11.2, 11.3), p(13.2, 7.9),
                      p(4.8, 7.9), p(6.8, 11.3), p(6, 14.8), closes: true)
                trace(p(9, 7.9), p(9, 3))
            case .close:
                trace(p(4.5, 4.5), p(13.5, 13.5))
                trace(p(4.5, 13.5), p(13.5, 4.5))
            case .complete:
                trace(p(3.4, 8.6), p(7.1, 5.2), p(14.6, 12.9))
            case .edit:
                trace(p(8.3, 14.7), p(3.6, 14.7), p(3.6, 3.6), p(14.4, 3.6), p(14.4, 7.5))
                trace(p(7.5, 7), p(8.5, 10.1), p(13, 14.6), p(15.1, 12.5), p(10.6, 8), p(7.5, 7), closes: true)
            case .delete:
                trace(p(4, 12), p(14, 12))
                trace(p(6.7, 12), p(6.7, 14.4), p(11.3, 14.4), p(11.3, 12))
                trace(p(5.4, 12), p(6.1, 4), p(11.9, 4), p(12.6, 12))
            case .plainText:
                drawGlyphText("Aa", size: 10.5)
            case .solidText:
                rect(1.9, 3.1, 14.2, 11.8)
                path.fill()
                NSGraphicsContext.current?.cgContext.setBlendMode(.destinationOut)
                drawGlyphText("Aa", size: 8.4)
                NSGraphicsContext.current?.cgContext.setBlendMode(.normal)
                path.removeAllPoints()
            case .borderText:
                rect(1.9, 3.1, 14.2, 11.8)
                drawGlyphText("Aa", size: 8.4)
            case .markerDot:
                dot(9, 9, 3.3)
            case .markerRing:
                circle(9, 9, 3.3)
            case .markerDiamond:
                trace(p(9, 13), p(13, 9), p(9, 5), p(5, 9), closes: true)
                path.fill()
            case .markerCounter:
                circle(9, 9, 6)
                trace(p(7.6, 10.2), p(9, 11.7), p(9, 6.4))
            case .blur:
                for (radius, opacity) in [(6.5, 0.17), (4.7, 0.31), (2.9, 0.55), (1.2, 0.9)] as [(CGFloat, CGFloat)] {
                    NSColor.black.withAlphaComponent(opacity).setFill()
                    dot(9, 9, radius)
                }
            }
            path.stroke()
            return true
        }
        image.isTemplate = true
        return image
    }
}

extension ShapeMode {
    func toolbarIcon(for tool: DrawingTool) -> ToolbarIcon {
        switch self {
        case .outline: tool == .ellipse ? .ellipse : .rectangle
        case .solid: tool == .ellipse ? .solidEllipse : .solidRectangle
        case .bordered: tool == .ellipse ? .borderedEllipse : .borderedRectangle
        }
    }
}

extension DrawingTool {
    var toolbarImage: NSImage { (ToolbarIcon(rawValue: rawValue) ?? .rectangle).image }
}

private func drawGlyphText(_ text: String, size: CGFloat) {
    let glyph = NSAttributedString(string: text, attributes: [
        .font: NSFont.systemFont(ofSize: size, weight: .medium), .foregroundColor: NSColor.black
    ])
    let extent = glyph.size()
    glyph.draw(at: NSPoint(x: (18 - extent.width) / 2, y: (18 - extent.height) / 2))
}
