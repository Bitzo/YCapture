import CoreGraphics

enum BrandMark {
    static func draw(in context: CGContext, rect: CGRect, primary: CGColor, accent: CGColor) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.minY)
        context.scaleBy(x: rect.width / 100, y: rect.height / 100)
        context.setLineJoin(.round)
        context.setLineCap(.round)

        context.setStrokeColor(accent)
        context.setLineWidth(5.8)
        for x: CGFloat in [10, 90] {
            for y: CGFloat in [10, 90] {
                let dx: CGFloat = x < 50 ? 16 : -16
                let dy: CGFloat = y < 50 ? 16 : -16
                context.move(to: CGPoint(x: x + dx, y: y))
                context.addLine(to: CGPoint(x: x, y: y))
                context.addLine(to: CGPoint(x: x, y: y + dy))
            }
        }
        context.strokePath()

        context.setStrokeColor(primary)
        context.setLineWidth(10.3)
        context.move(to: CGPoint(x: 28, y: 71))
        context.addLine(to: CGPoint(x: 50, y: 48))
        context.addLine(to: CGPoint(x: 72, y: 71))
        context.move(to: CGPoint(x: 50, y: 48))
        context.addLine(to: CGPoint(x: 50, y: 27))
        context.strokePath()
        context.restoreGState()
    }
}
