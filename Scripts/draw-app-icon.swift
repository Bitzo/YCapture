import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

@main enum DrawAppIcon {
    static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let representations: [(String, Int, String)] = [
            ("icp4", 16, "icon_16x16.png"), ("icp5", 32, "icon_32x32.png"),
            ("ic11", 32, "icon_16x16@2x.png"), ("ic12", 64, "icon_32x32@2x.png"),
            ("ic07", 128, "icon_128x128.png"), ("ic08", 256, "icon_256x256.png"),
            ("ic13", 256, "icon_128x128@2x.png"), ("ic09", 512, "icon_512x512.png"),
            ("ic14", 512, "icon_256x256@2x.png"), ("ic10", 1024, "icon_512x512@2x.png")
        ]
        var contents = Data()
        for (tag, side, file) in representations {
            let url = directory.appendingPathComponent(file)
            try save(side: side, to: url)
            let png = try Data(contentsOf: url)
            contents.append(contentsOf: tag.utf8)
            appendLength(png.count + 8, to: &contents)
            contents.append(png)
        }
        var icns = Data("icns".utf8)
        appendLength(contents.count + 8, to: &icns)
        icns.append(contents)
        try icns.write(to: URL(fileURLWithPath: CommandLine.arguments[2]), options: .atomic)
    }

    private static func appendLength(_ count: Int, to data: inout Data) {
        var length = UInt32(count).bigEndian
        withUnsafeBytes(of: &length) { data.append(contentsOf: $0) }
    }

    static func save(side: Int, to url: URL) throws {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let scale = CGFloat(side) / 1024
        context.scaleBy(x: scale, y: scale)
        let tile = CGRect(x: 75, y: 75, width: 874, height: 874)
        let shape = CGPath(roundedRect: tile, cornerWidth: 204, cornerHeight: 204, transform: nil)
        context.saveGState()
        context.addPath(shape)
        context.clip()

        func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
            CGColor(srgbRed: r, green: g, blue: b, alpha: a)
        }
        let base = CGGradient(colorsSpace: space, colors: [
            color(0.04, 0.10, 0.22), color(0.06, 0.19, 0.37), color(0.12, 0.38, 0.72)
        ] as CFArray, locations: [0, 0.53, 1])!
        context.drawLinearGradient(base, start: CGPoint(x: 250, y: 120), end: CGPoint(x: 785, y: 905),
                                   options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])

        let glow = CGGradient(colorsSpace: space, colors: [
            color(0.15, 0.60, 1, 0.45), color(0.15, 0.60, 1, 0)
        ] as CFArray, locations: [0, 1])!
        let center = CGPoint(x: 628, y: 746)
        context.drawRadialGradient(glow, startCenter: center, startRadius: 80,
                                   endCenter: center, endRadius: 620, options: [.drawsBeforeStartLocation])
        BrandMark.draw(in: context, rect: CGRect(x: 233, y: 233, width: 558, height: 558),
                       primary: color(0.97, 0.99, 1), accent: color(0.53, 0.80, 1))
        context.restoreGState()

        context.setLineWidth(3.5)
        context.setStrokeColor(color(0.56, 0.79, 1, 0.55))
        context.addPath(CGPath(roundedRect: tile.insetBy(dx: 2, dy: 2), cornerWidth: 202, cornerHeight: 202, transform: nil))
        context.strokePath()
        guard let image = context.makeImage(),
              let target = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw CocoaError(.fileWriteUnknown) }
        CGImageDestinationAddImage(target, image, nil)
        guard CGImageDestinationFinalize(target) else { throw CocoaError(.fileWriteUnknown) }
    }
}
