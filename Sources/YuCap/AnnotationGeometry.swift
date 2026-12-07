import AppKit
import CoreText

extension Annotation {
    func bounds(scale: CGFloat) -> CGRect {
        let first = points[0]
        switch tool {
        case .number:
            let diameter = style.size * scale
            return CGRect(x: first.x - diameter / 2, y: first.y - diameter / 2, width: diameter, height: diameter)
        case .text:
            return labelBounds(scale: scale)
        case .callout:
            let radius = 5 * scale
            let marker = CGRect(x: first.x - radius, y: first.y - radius, width: radius * 2, height: radius * 2)
            return labelBounds(scale: scale).union(marker)
        default:
            return points.dropFirst().reduce(CGRect(origin: first, size: .zero)) {
                $0.union(CGRect(origin: $1, size: .zero))
            }
        }
    }

    var textPosition: CGPoint { points[points.count - 1] }

    func labelPadding(scale: CGFloat) -> CGSize {
        style.decoration == .plain ? .zero : CGSize(width: 8 * scale, height: 5 * scale)
    }

    func textLayout(scale: CGFloat) -> LabelTextLayout {
        LabelTextLayout(text: text, font: .systemFont(ofSize: style.size * scale, weight: .semibold),
                        color: style.color, width: textWidth)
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
        let box = bounds(scale: scale)
        let margin = tolerance + style.size * scale / 2
        switch tool {
        case .line, .arrow, .pen, .highlight:
            if points.count == 1 { return distance(point, to: points[0]) <= margin }
            return zip(points, points.dropFirst()).contains { start, end in
                distance(point, toSegmentFrom: start, to: end) <= margin
            } || (tool == .arrow && distance(point, to: points[points.count - 1]) <= margin * 1.4)
        case .ellipse, .number:
            let edge = tool == .ellipse ? margin : tolerance
            guard ellipseContains(point, in: box.insetBy(dx: -edge, dy: -edge)) else { return false }
            return tool == .number || includesInterior || !ellipseContains(point, in: box.insetBy(dx: edge, dy: edge))
        case .callout:
            return labelBounds(scale: scale).insetBy(dx: -tolerance, dy: -tolerance).contains(point)
                || distance(point, to: points[0]) <= 5 * scale + tolerance
                || distance(point, toSegmentFrom: points[0], to: leaderEnd(scale: scale)) <= tolerance
        case .rectangle, .focus:
            let edge = tool == .focus ? tolerance : margin
            return box.insetBy(dx: -edge, dy: -edge).contains(point)
                && (includesInterior || !box.insetBy(dx: edge, dy: edge).contains(point))
        default:
            return box.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        }
    }

    func handles(scale: CGFloat, padding: CGFloat) -> [CGPoint] {
        switch tool {
        case .line, .arrow:
            return [points[0], points[points.count - 1]]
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
        guard let handle else {
            updated.points = points.map { CGPoint(x: $0.x + dx, y: $0.y + dy) }
            return updated
        }
        switch tool {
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
