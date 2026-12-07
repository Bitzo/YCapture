import CoreGraphics
import Foundation

@main struct ScrollStitcherTests {
    static func main() {
        let tests = ScrollStitcherTests()
        tests.testDownwardCapturePreservesPixelsAcrossTwoSeams()
        tests.testUnmatchedFrameLeavesLastGoodFrameAvailable()
        print("通过 2 项滚动拼接检查")
    }

    func testDownwardCapturePreservesPixelsAcrossTwoSeams() {
        let page = makePage(seed: 42)
        var stitcher = requireValue(ScrollStitcher(first: crop(page, y: 0, height: 140)))
        checkEqual(stitcher.append(crop(page, y: 0, height: 140)), .unchanged)
        checkEqual(stitcher.append(crop(page, y: 42, height: 140)), .appended)
        checkEqual(stitcher.append(crop(page, y: 113, height: 140)), .appended)
        checkEqual(stitcher.height, 253)

        let output = requireValue(stitcher.image())
        let expected = crop(page, y: 0, height: 253)
        // Redraw both images so their row padding and pixel format are identical.
        checkEqual(normalizedBytes(output), normalizedBytes(expected))
    }

    func testUnmatchedFrameLeavesLastGoodFrameAvailable() {
        let page = makePage(seed: 12)
        let other = makePage(seed: 71)
        var stitcher = requireValue(ScrollStitcher(first: crop(page, y: 0, height: 140)))
        checkEqual(stitcher.append(crop(other, y: 0, height: 140)), .unmatched)
        checkEqual(stitcher.height, 140)
        checkEqual(stitcher.append(crop(page, y: 31, height: 140)), .appended)
        checkEqual(stitcher.height, 171)
    }

    private func makePage(seed: UInt64) -> CGImage {
        let context = requireValue(makeBitmap(width: 80, height: 400))
        var random = seed
        for y in 0..<400 {
            random = random &* 6364136223846793005 &+ 1
            let gray = CGFloat((random >> 32) & 255) / 255
            context.setFillColor(gray: gray, alpha: 1)
            context.fill(CGRect(x: 0, y: y, width: 80, height: 1))
        }
        return requireValue(context.makeImage())
    }

    private func crop(_ image: CGImage, y: Int, height: Int) -> CGImage {
        requireValue(image.cropping(to: CGRect(x: 0, y: y, width: image.width, height: height)))
    }

    private func normalizedBytes(_ image: CGImage) -> Data {
        let context = requireValue(makeBitmap(width: image.width, height: image.height))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return Data(bytes: requireValue(context.data), count: context.bytesPerRow * image.height)
    }
}

private func checkEqual<Value: Equatable>(_ actual: Value, _ expected: Value,
                                          file: StaticString = #fileID, line: UInt = #line) {
    precondition(actual == expected, "Values differ", file: file, line: line)
}

private func requireValue<Value>(_ value: Value?, file: StaticString = #fileID, line: UInt = #line) -> Value {
    guard let value else { fatalError("Expected a value", file: file, line: line) }
    return value
}
