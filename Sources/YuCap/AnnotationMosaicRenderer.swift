import CoreGraphics
import CoreImage

private let blurContext = CIContext()

func drawMosaic(_ rect: CGRect, from image: CGImage, mode: MosaicMode, size: CGFloat, in context: CGContext) {
    let imageBounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
    let pixels = rect.integral.intersection(imageBounds)
    guard !pixels.isEmpty else { return }
    let crop = CGRect(x: pixels.minX, y: imageBounds.height - pixels.maxY, width: pixels.width, height: pixels.height)
    guard let patch = image.cropping(to: crop) else { return }
    switch mode {
    case .pixelated:
        let width = max(1, Int(pixels.width / size))
        let height = max(1, Int(pixels.height / size))
        guard let reduced = makeBitmap(width: width, height: height) else { return }
        reduced.interpolationQuality = .medium
        reduced.draw(patch, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let mosaic = reduced.makeImage() else { return }
        context.interpolationQuality = .none
        context.draw(mosaic, in: pixels)
    case .blurred:
        let source = CIImage(cgImage: patch)
        let effect = source.clampedToExtent().applyingGaussianBlur(sigma: max(1, size / 2))
        guard let blurred = blurContext.createCGImage(effect, from: source.extent) else { return }
        context.draw(blurred, in: pixels)
    }
}
