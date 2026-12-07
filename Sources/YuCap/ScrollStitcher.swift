import CoreGraphics

struct ScrollStitcher {
    enum Update: Equatable { case appended, unchanged, unmatched, full }

    private let width: Int
    private let frameHeight: Int
    private var previous: Sample
    private var strips: [CGImage]
    private(set) var height: Int

    init?(first: CGImage) {
        guard let sample = Sample(first) else { return nil }
        width = first.width
        frameHeight = first.height
        height = first.height
        previous = sample
        strips = [first]
    }

    mutating func append(_ image: CGImage) -> Update {
        guard image.width == width, image.height == frameHeight, let next = Sample(image) else { return .unmatched }
        let unshiftedError = previous.distance(to: next, offset: 0)
        if unshiftedError < 0.7 { return .unchanged }
        let maxOffset = frameHeight - max(32, frameHeight / 4)
        guard maxOffset >= 2 else { return .unmatched }
        var bestOffset = 0
        var bestError = Double.infinity
        var scores: [Double] = [bestError]
        for offset in 1...maxOffset {
            let error = previous.distance(to: next, offset: offset)
            scores.append(error)
            if error < bestError {
                bestError = error
                bestOffset = offset
            }
        }
        guard bestError <= 5, bestError + 0.7 < unshiftedError,
              !scores.enumerated().contains(where: {
                  abs($0.offset - bestOffset) > 5 && $0.element <= bestError + 0.45
              }) else { return .unmatched }
        guard height + bestOffset <= min(24_000, 24_000_000 / width) else { return .full }
        let bottom = CGRect(x: 0, y: frameHeight - bestOffset, width: width, height: bestOffset)
        guard let strip = image.cropping(to: bottom),
              let storage = makeBitmap(width: width, height: bestOffset) else { return .unmatched }
        // Cropped images can retain their full backing frame. Keep only the strip pixels.
        storage.draw(strip, in: CGRect(x: 0, y: 0, width: width, height: bestOffset))
        guard let saved = storage.makeImage() else { return .unmatched }
        strips.append(saved)
        height += bestOffset
        previous = next
        return .appended
    }

    func image() -> CGImage? {
        if strips.count == 1 { return strips[0] }
        guard let context = makeBitmap(width: width, height: height) else { return nil }
        var y = height
        for strip in strips {
            y -= strip.height
            context.draw(strip, in: CGRect(x: 0, y: y, width: width, height: strip.height))
        }
        return context.makeImage()
    }

    private struct Sample {
        static let columns = 32
        let height: Int
        let bytes: [UInt8]

        init?(_ image: CGImage) {
            let height = image.height
            var buffer = [UInt8](repeating: 0, count: height * Self.columns)
            let success = buffer.withUnsafeMutableBytes { data -> Bool in
                guard let context = CGContext(data: data.baseAddress, width: Self.columns, height: height,
                                              bitsPerComponent: 8, bytesPerRow: Self.columns,
                                              space: CGColorSpaceCreateDeviceGray(),
                                              bitmapInfo: CGImageAlphaInfo.none.rawValue)
                else { return false }
                context.interpolationQuality = .medium
                context.draw(image, in: CGRect(x: 0, y: 0, width: Self.columns, height: height))
                return true
            }
            guard success else { return nil }
            self.height = height
            bytes = buffer
        }

        func distance(to next: Sample, offset: Int) -> Double {
            let overlap = height - offset
            let inset = min(overlap / 8, 12)
            var difference = 0
            var count = 0
            for row in stride(from: inset, to: overlap - inset, by: max(1, overlap / 48)) {
                let old = (row + offset) * Self.columns
                let new = row * Self.columns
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
