import CoreGraphics

struct ScrollStitcher {
    enum Axis { case vertical, horizontal }
    enum Update: Equatable { case appended, unchanged, unmatched, full }

    private let axis: Axis
    private let frameLength: Int
    private let breadth: Int
    private var previous: Sample
    private var position = 0
    private var start = 0
    private var end: Int
    private var strips: [CGImage]

    private var length: Int { end - start }
    var width: Int { axis == .vertical ? breadth : length }
    var height: Int { axis == .vertical ? length : breadth }

    init?(first: CGImage, axis: Axis = .vertical) {
        guard let sample = Sample(first, axis: axis) else { return nil }
        self.axis = axis
        frameLength = axis == .vertical ? first.height : first.width
        breadth = axis == .vertical ? first.width : first.height
        end = frameLength
        previous = sample
        strips = [first]
    }

    mutating func append(_ image: CGImage) -> Update {
        guard image.width == stripsFrameWidth, image.height == stripsFrameHeight,
              let next = Sample(image, axis: axis) else { return .unmatched }
        let unshiftedError = previous.distance(to: next, offset: 0)
        if unshiftedError < 0.7 { return .unchanged }

        let maxOffset = frameLength - max(min(32, frameLength / 2), frameLength / 4)
        guard maxOffset > 0 else { return .unmatched }
        var bestOffset = 0
        var bestError = Double.infinity
        var scores: [(offset: Int, error: Double)] = []
        for offset in -maxOffset...maxOffset where offset != 0 {
            let error = previous.distance(to: next, offset: offset)
            scores.append((offset, error))
            if error < bestError {
                bestError = error
                bestOffset = offset
            }
        }
        guard bestError <= 5, bestError + 0.7 < unshiftedError,
              !scores.contains(where: {
                  abs($0.offset - bestOffset) > 5 && $0.error <= bestError + 0.45
              }) else { return .unmatched }

        let nextPosition = position + bestOffset
        let nextEnd = nextPosition + frameLength
        let added = max(start - nextPosition, nextEnd - end)
        if added <= 0 {
            previous = next
            position = nextPosition
            return .unchanged
        }
        guard length + added <= min(24_000, 24_000_000 / breadth) else { return .full }
        let prepend = nextPosition < start
        let offset = prepend ? 0 : frameLength - added
        let crop = axis == .vertical
            ? CGRect(x: 0, y: offset, width: breadth, height: added)
            : CGRect(x: offset, y: 0, width: added, height: breadth)
        guard let strip = image.cropping(to: crop),
              let storage = makeBitmap(width: strip.width, height: strip.height) else { return .unmatched }
        // Copy the strip so it does not retain the full frame's backing storage.
        storage.draw(strip, in: CGRect(x: 0, y: 0, width: strip.width, height: strip.height))
        guard let saved = storage.makeImage() else { return .unmatched }
        if prepend {
            strips.insert(saved, at: 0)
            start = nextPosition
        } else {
            strips.append(saved)
            end = nextEnd
        }
        position = nextPosition
        previous = next
        return .appended
    }

    private var stripsFrameWidth: Int { axis == .vertical ? breadth : frameLength }
    private var stripsFrameHeight: Int { axis == .vertical ? frameLength : breadth }

    func image() -> CGImage? {
        if strips.count == 1 { return strips[0] }
        return render(width: width, height: height)
    }

    func preview(maxWidth: Int, maxHeight: Int) -> CGImage? {
        let scale = min(1, Double(maxWidth) / Double(width), Double(maxHeight) / Double(height))
        return render(width: max(1, Int((Double(width) * scale).rounded())),
                      height: max(1, Int((Double(height) * scale).rounded())))
    }

    private func render(width: Int, height: Int) -> CGImage? {
        guard let context = makeBitmap(width: width, height: height) else { return nil }
        let renderLength = axis == .vertical ? height : width
        var consumed = 0
        var edge: CGFloat = 0
        for strip in strips {
            consumed += axis == .vertical ? strip.height : strip.width
            let nextEdge = (CGFloat(consumed) * CGFloat(renderLength) / CGFloat(length)).rounded()
            if nextEdge > edge {
                let rect = axis == .vertical
                    ? CGRect(x: 0, y: CGFloat(height) - nextEdge, width: CGFloat(width), height: nextEdge - edge)
                    : CGRect(x: edge, y: 0, width: nextEdge - edge, height: CGFloat(height))
                context.draw(strip, in: rect)
            }
            edge = nextEdge
        }
        return context.makeImage()
    }

    private struct Sample {
        static let columns = 32
        let length: Int
        let bytes: [UInt8]

        init?(_ image: CGImage, axis: Axis) {
            let length = axis == .vertical ? image.height : image.width
            var buffer = [UInt8](repeating: 0, count: length * Self.columns)
            let success = buffer.withUnsafeMutableBytes { data -> Bool in
                guard let context = CGContext(data: data.baseAddress, width: Self.columns, height: length,
                                              bitsPerComponent: 8, bytesPerRow: Self.columns,
                                              space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: CGImageAlphaInfo.none.rawValue)
                else { return false }
                context.interpolationQuality = .medium
                if axis == .vertical {
                    context.draw(image, in: CGRect(x: 0, y: 0, width: Self.columns, height: length))
                } else {
                    // The sampler reads along rows. Rotate so the leftmost column is read first.
                    context.scaleBy(x: CGFloat(Self.columns) / CGFloat(image.height), y: 1)
                    context.translateBy(x: 0, y: CGFloat(length))
                    context.rotate(by: -.pi / 2)
                    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
                }
                return true
            }
            guard success else { return nil }
            self.length = length
            bytes = buffer
        }

        func distance(to next: Sample, offset: Int) -> Double {
            let overlap = length - abs(offset)
            let oldStart = max(0, offset)
            let newStart = max(0, -offset)
            let inset = min(overlap / 8, 12)
            var difference = 0
            var count = 0
            for row in stride(from: inset, to: overlap - inset, by: max(1, overlap / 48)) {
                let old = (row + oldStart) * Self.columns
                let new = (row + newStart) * Self.columns
                for column in 3..<(Self.columns - 3) {
                    difference += abs(Int(bytes[old + column]) - Int(next.bytes[new + column]))
                    count += 1
                }
            }
            return Double(difference) / Double(max(1, count))
        }
    }
}

func makeBitmap(width: Int, height: Int) -> CGContext? {
    CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
              space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
}
