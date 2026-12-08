import AppKit
import CoreText

extension Annotation {
    func bounds(scale: CGFloat) -> CGRect {
        let first = points[0]
        switch tool {
        case .line, .arrow:
            let box = linePath(scale: scale).boundingBoxOfPath
            return box.isNull ? CGRect(origin: first, size: .zero) : box
        case .number:
            let diameter = style.size * scale
            return CGRect(x: first.x - diameter / 2, y: first.y - diameter / 2, width: diameter, height: diameter)
        case .text:
            return labelBounds(scale: scale)
        case .callout:
            let radius = calloutMarkerRadius(scale: scale) + scale
            let marker = CGRect(x: first.x - radius, y: first.y - radius, width: radius * 2, height: radius * 2)
            return labelBounds(scale: scale).union(marker)
        default:
            return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) {
                $0.union(CGRect(origin: $1, size: .zero))
            }
        }
    }

    private var lineGeometry: (midpoint: CGPoint, normal: CGVector, length: CGFloat) {
        let first = points[0]
        let last = points[points.count - 1]
        let dx = last.x - first.x
        let dy = last.y - first.y
        let length = hypot(dx, dy)
        let normal = length > 0 ? CGVector(dx: -dy / length, dy: dx / length) : .zero
        return (CGPoint(x: first.x + dx / 2, y: first.y + dy / 2), normal, length)
    }

    func linePath(scale: CGFloat) -> CGPath {
        let first = points[0]
        let last = points[points.count - 1]
        let line = lineGeometry
        let path = CGMutablePath()
        path.move(to: first)
        guard line.length > 0 else {
            path.addLine(to: last)
            return path
        }
        var tangentStart = first
        if style.lineBend == 0 {
            path.addLine(to: last)
        } else {
            // The diamond is on the curve at t = 0.5, halfway to the quadratic control point.
            let offset = style.lineBend * line.length * 2
            let control = CGPoint(x: line.midpoint.x + line.normal.dx * offset,
                                  y: line.midpoint.y + line.normal.dy * offset)
            path.addQuadCurve(to: last, control: control)
            tangentStart = control
        }
        if tool == .arrow {
            let angle = atan2(last.y - tangentStart.y, last.x - tangentStart.x)
            let length = min(max(9, style.size * 4) * scale, line.length * 0.7)
            for side in [-0.52, 0.52] {
                path.move(to: last)
                path.addLine(to: CGPoint(x: last.x - length * cos(angle + side),
                                         y: last.y - length * sin(angle + side)))
            }
        }
        return path
    }

    func rectanglePath(scale: CGFloat) -> CGPath {
        let box = bounds(scale: scale)
        let radius = min(style.cornerRadius * scale, box.width / 2, box.height / 2)
        guard radius > 0 else { return CGPath(rect: box, transform: nil) }
        return CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    var textPosition: CGPoint { points[points.count - 1] }

    var isNumberedCallout: Bool { tool == .callout && style.marker == .counter }

    func calloutMarkerRadius(scale: CGFloat) -> CGFloat {
        (style.marker == .counter ? 9 : 4) * scale
    }

    func hitsCalloutMarker(at point: CGPoint, tolerance: CGFloat, scale: CGFloat) -> Bool {
        tool == .callout
            && distance(point, to: points[0]) <= calloutMarkerRadius(scale: scale) + scale + tolerance
            && !labelBounds(scale: scale).contains(point)
    }

    func labelPadding(scale: CGFloat) -> CGSize {
        style.decoration == .plain ? .zero : CGSize(width: 8 * scale, height: 5 * scale)
    }

    func textLayout(scale: CGFloat) -> LabelTextLayout {
        LabelTextLayout(text: text, font: labelFont(scale: scale),
                        color: style.color, width: textWidth)
    }

    func labelFont(scale: CGFloat) -> NSFont {
        .systemFont(ofSize: style.size * scale, weight: .semibold)
    }

    func labelBounds(scale: CGFloat) -> CGRect {
        let padding = labelPadding(scale: scale)
        let text = textLayout(scale: scale)
        let width = text.size.width + padding.width * 2
        let height = text.size.height + padding.height * 2
        return CGRect(x: textPosition.x, y: textPosition.y - height, width: width, height: height)
    }

    func labelPath(scale: CGFloat) -> CGPath {
        let radius = style.decoration == .plain ? 0 : 5 * scale
        return CGPath(roundedRect: labelBounds(scale: scale), cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    func leaderEnd(scale: CGFloat) -> CGPoint {
        let box = labelBounds(scale: scale)
        let anchor = points[0]
        let shape = labelPath(scale: scale)
        guard !shape.contains(anchor) else { return anchor }
        let corner = CGPoint(x: anchor.x < box.midX ? box.minX : box.maxX,
                             y: anchor.y < box.midY ? box.minY : box.maxY)
        let dx = box.midX - corner.x
        let dy = box.midY - corner.y
        var outside: CGFloat = 0
        var inside: CGFloat = 1
        for _ in 0..<16 {
            let middle = (outside + inside) / 2
            let probe = CGPoint(x: corner.x + dx * middle, y: corner.y + dy * middle)
            if shape.contains(probe) { inside = middle } else { outside = middle }
        }
        // Enter the visible rounded corner slightly so anti-aliasing can't leave a gap.
        let fraction = min(1, inside + (0.65 * scale) / max(1, hypot(dx, dy)))
        return CGPoint(x: corner.x + dx * fraction, y: corner.y + dy * fraction)
    }

    func contains(_ point: CGPoint, tolerance: CGFloat, scale: CGFloat, includesInterior: Bool) -> Bool {
        let strokeWidth = tool.supportsShapeMode && style.shapeMode == .solid ? 0 : style.size * scale
        let margin = tolerance + strokeWidth / 2
        switch tool {
        case .line, .arrow:
            if points.first == points.last { return distance(point, to: points[0]) <= margin }
            return linePath(scale: scale).copy(strokingWithWidth: margin * 2, lineCap: .round, lineJoin: .round,
                                              miterLimit: 1).contains(point)
        case .pen, .highlight:
            if points.count == 1 { return distance(point, to: points[0]) <= margin }
            return zip(points, points.dropFirst()).contains { start, end in
                distance(point, toSegmentFrom: start, to: end) <= margin
            }
        case .ellipse, .number:
            let box = bounds(scale: scale)
            let edge = tool == .ellipse ? margin : tolerance
            guard ellipseContains(point, in: box.insetBy(dx: -edge, dy: -edge)) else { return false }
            return tool == .number || includesInterior || !ellipseContains(point, in: box.insetBy(dx: edge, dy: edge))
        case .callout:
            return labelBounds(scale: scale).insetBy(dx: -tolerance, dy: -tolerance).contains(point)
                || hitsCalloutMarker(at: point, tolerance: tolerance, scale: scale)
                || distance(point, toSegmentFrom: points[0], to: leaderEnd(scale: scale)) <= tolerance
        case .rectangle where style.cornerRadius > 0:
            let path = rectanglePath(scale: scale)
            return (includesInterior && path.contains(point))
                || path.copy(strokingWithWidth: margin * 2, lineCap: .round, lineJoin: .round,
                             miterLimit: 1).contains(point)
        case .rectangle, .focus:
            let box = bounds(scale: scale)
            let edge = tool == .focus ? tolerance : margin
            return box.insetBy(dx: -edge, dy: -edge).contains(point)
                && (includesInterior || !box.insetBy(dx: edge, dy: edge).contains(point))
        default:
            return bounds(scale: scale).insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        }
    }

    func handles(scale: CGFloat, padding: CGFloat) -> [CGPoint] {
        switch tool {
        case .line, .arrow:
            let line = lineGeometry
            let offset = style.lineBend * line.length
            let center = CGPoint(x: line.midpoint.x + line.normal.dx * offset,
                                 y: line.midpoint.y + line.normal.dy * offset)
            return [points[0], points[points.count - 1], center]
        case .callout:
            let box = labelBounds(scale: scale).insetBy(dx: -padding, dy: -padding)
            return [points[0], textPosition, CGPoint(x: box.maxX, y: box.midY)]
        case .text:
            return [textPosition, CGPoint(x: labelBounds(scale: scale).maxX + padding, y: labelBounds(scale: scale).midY)]
        case .number:
            let box = bounds(scale: scale).insetBy(dx: -padding, dy: -padding)
            return [CGPoint(x: box.maxX, y: box.minY)]
        default:
            let box = bounds(scale: scale).insetBy(dx: -padding, dy: -padding)
            return [
                CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.midX, y: box.minY), CGPoint(x: box.maxX, y: box.minY),
                CGPoint(x: box.minX, y: box.midY), CGPoint(x: box.maxX, y: box.midY),
                CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.midX, y: box.maxY), CGPoint(x: box.maxX, y: box.maxY)
            ]
        }
    }

    func edited(from start: CGPoint, to point: CGPoint, handle: Int?, scale: CGFloat) -> Annotation {
        var updated = self
        let dx = point.x - start.x
        let dy = point.y - start.y
        if tool == .callout && handle == nil {
            updated.points[1].x += dx
            updated.points[1].y += dy
            return updated
        }
        guard let handle else {
            updated.points = points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
            return updated
        }
        switch tool {
        case .line where handle == 2, .arrow where handle == 2:
            let line = lineGeometry
            guard line.length > 0 else { return updated }
            let offset = style.lineBend * line.length + dx * line.normal.dx + dy * line.normal.dy
            let range = ToolStyle.lineBendRange
            updated.style.lineBend = abs(offset) < scale ? 0 : min(range.upperBound, max(range.lowerBound, offset / line.length))
        case .line, .arrow:
            let index = handle == 0 ? 0 : points.count - 1
            updated.points[index].x += dx
            updated.points[index].y += dy
        case .callout where handle < 2:
            updated.points[handle].x += dx
            updated.points[handle].y += dy
        case .text where handle == 0:
            updated.points[0].x += dx
            updated.points[0].y += dy
        case .text, .callout:
            updated.textWidth = max(20 * scale, textLayout(scale: scale).size.width + dx)
        case .number:
            let box = bounds(scale: scale)
            let size = style.size * (box.width + dx - dy) / max(1, box.width)
            updated.style.size = min(tool.sizeRange.upperBound, max(tool.sizeRange.lowerBound, size)).rounded()
        default:
            let box = bounds(scale: scale)
            let left = [0, 3, 5].contains(handle)
            let right = [2, 4, 7].contains(handle)
            let bottom = handle < 3
            let top = handle > 4
            let minX = left ? min(box.maxX - 1, box.minX + dx) : box.minX
            let maxX = right ? max(box.minX + 1, box.maxX + dx) : box.maxX
            let minY = bottom ? min(box.maxY - 1, box.minY + dy) : box.minY
            let maxY = top ? max(box.minY + 1, box.maxY + dy) : box.maxY
            updated.points = points.map { point in
                let x = box.width > 0 ? (point.x - box.minX) / box.width : 0.5
                let y = box.height > 0 ? (point.y - box.minY) / box.height : 0.5
                return CGPoint(x: minX + x * (maxX - minX), y: minY + y * (maxY - minY))
            }
        }
        return updated
    }
}

private func ellipseContains(_ point: CGPoint, in bounds: CGRect) -> Bool {
    guard !bounds.isEmpty else { return false }
    let x = (point.x - bounds.midX) / (bounds.width / 2)
    let y = (point.y - bounds.midY) / (bounds.height / 2)
    return x * x + y * y <= 1
}

func textLine(_ text: String, size: CGFloat, color: NSColor) -> CTLine {
    let string = NSAttributedString(string: text, attributes: [
        .font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: color
    ])
    return CTLineCreateWithAttributedString(string)
}

func distance(_ a: CGPoint, to b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

private func distance(_ point: CGPoint, toSegmentFrom start: CGPoint, to end: CGPoint) -> CGFloat {
    let dx = end.x - start.x
    let dy = end.y - start.y
    let lengthSquared = dx * dx + dy * dy
    guard lengthSquared > 0 else { return distance(point, to: start) }
    let fraction = ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared
    let t = max(0, min(fraction, 1))
    return distance(point, to: CGPoint(x: start.x + dx * t, y: start.y + dy * t))
}
