import AppKit

enum ShapeMode: String, CaseIterable {
    case outline, solid, bordered

    var label: String {
        switch self {
        case .outline: L10n.text("style.default")
        case .solid: L10n.text("style.solid")
        case .bordered: L10n.text("style.bordered")
        }
    }
}

enum TextDecoration: String, CaseIterable {
    case plain, solid, border

    var label: String {
        switch self {
        case .plain: L10n.text("style.plainText")
        case .solid: L10n.text("style.solidBackground")
        case .border: L10n.text("style.border")
        }
    }
}

enum CalloutMarker: String, CaseIterable {
    case dot, ring, diamond, counter

    var label: String {
        switch self {
        case .dot: L10n.text("style.dot")
        case .ring: L10n.text("style.ring")
        case .diamond: L10n.text("style.diamond")
        case .counter: L10n.text("style.counter")
        }
    }
}

enum MosaicMode: String, CaseIterable {
    case pixelated, blurred

    var label: String {
        switch self {
        case .pixelated: L10n.text("style.pixelated")
        case .blurred: L10n.text("style.gaussianBlur")
        }
    }
}

struct ToolStyle: Equatable {
    static let cornerRadiusRange: ClosedRange<Double> = 0...100
    static let lineBendRange: ClosedRange<Double> = -2...2
    static let defaultLineBend: CGFloat = 0.22
    static let blurStrengthRange: ClosedRange<Double> = 4...30

    var color: NSColor
    var size: CGFloat
    var shapeMode: ShapeMode
    var shapeFillColor: NSColor
    var cornerRadius: CGFloat
    var lineBend: CGFloat
    var opacity: CGFloat
    var decoration: TextDecoration
    var decorationColor: NSColor
    var marker: CalloutMarker
    var markerColor: NSColor
    var mosaicMode: MosaicMode
    var blurStrength: CGFloat

    init(tool: DrawingTool, defaults: UserDefaults = .standard) {
        let saved = defaults.dictionary(forKey: tool.styleKey) ?? [:]
        let defaultColor: NSColor = tool == .highlight ? .systemYellow : tool == .callout ? .white : .systemRed
        color = Self.readColor(saved["color"], fallback: defaultColor)
        let size = Self.value(saved["size"], range: tool.sizeRange, fallback: tool.defaultSize)
        self.size = size
        shapeMode = ShapeMode(rawValue: saved["shapeMode"] as? String ?? "") ?? .outline
        shapeFillColor = Self.readColor(saved["shapeFillColor"], fallback: .white)
        cornerRadius = Self.value(saved["cornerRadius"], range: Self.cornerRadiusRange, fallback: 0)
        lineBend = Self.value(saved["lineBend"], range: Self.lineBendRange, fallback: 0)
        opacity = Self.value(saved["opacity"], range: 10...85, fallback: tool == .focus ? 57 : 40)
        decoration = TextDecoration(rawValue: saved["decoration"] as? String ?? "") ?? (tool == .callout ? .solid : .plain)
        decorationColor = Self.readColor(saved["decorationColor"], fallback: tool == .callout ? .systemRed : .white)
        marker = CalloutMarker(rawValue: saved["marker"] as? String ?? "") ?? .ring
        markerColor = Self.readColor(saved["markerColor"], fallback: .systemRed)
        mosaicMode = MosaicMode(rawValue: saved["mosaicMode"] as? String ?? "") ?? .pixelated
        let defaultBlurStrength = DrawingTool.mosaic.defaultSize
        let legacyBlurStrength = tool == .mosaic ? min(size, Self.blurStrengthRange.upperBound) : defaultBlurStrength
        blurStrength = Self.value(saved["blurStrength"], range: Self.blurStrengthRange, fallback: legacyBlurStrength)
    }

    func save(for tool: DrawingTool, defaults: UserDefaults = .standard) {
        var values: [String: Any] = ["size": size, "opacity": opacity,
                                     "decoration": decoration.rawValue, "marker": marker.rawValue,
                                     "mosaicMode": mosaicMode.rawValue]
        if tool == .rectangle { values["cornerRadius"] = cornerRadius }
        if tool.supportsCurves { values["lineBend"] = lineBend }
        if tool == .mosaic { values["blurStrength"] = blurStrength }
        var colors = [("color", color), ("decorationColor", decorationColor), ("markerColor", markerColor)]
        if tool.supportsShapeMode {
            values["shapeMode"] = shapeMode.rawValue
            colors.append(("shapeFillColor", shapeFillColor))
        }
        for (key, value) in colors {
            if let rgb = value.usingColorSpace(.sRGB) {
                values[key] = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent]
            }
        }
        defaults.set(values, forKey: tool.styleKey)
    }

    private static func readColor(_ saved: Any?, fallback: NSColor) -> NSColor {
        guard let values = saved as? [Double], values.count == 3, values.allSatisfy({ (0...1).contains($0) }) else {
            return fallback
        }
        return NSColor(srgbRed: values[0], green: values[1], blue: values[2], alpha: 1)
    }

    private static func value(_ saved: Any?, range: ClosedRange<Double>, fallback: CGFloat) -> CGFloat {
        guard let value = (saved as? NSNumber)?.doubleValue, range.contains(value) else { return fallback }
        return value
    }
}

extension DrawingTool {
    var styleKey: String { "annotation.style.\(rawValue)" }
    var usesColor: Bool { self != .mosaic && self != .focus }
    var usesOpacity: Bool { self == .highlight || self == .focus }
    var usesText: Bool { self == .text || self == .callout }
    var supportsShapeMode: Bool { self == .rectangle || self == .ellipse }
    var supportsCurves: Bool { self == .line || self == .arrow }

    var sizeLabel: String? {
        switch self {
        case .text, .callout: L10n.text("style.fontSize")
        case .number: L10n.text("style.dotDiameter")
        case .mosaic: L10n.text("style.pixelated")
        case .focus: nil
        default: L10n.text("style.thickness")
        }
    }

    var defaultSize: CGFloat {
        switch self {
        case .text, .callout: 18
        case .number: 24
        case .mosaic: 14
        case .highlight: 13
        default: 3
        }
    }

    var sizeRange: ClosedRange<Double> {
        switch self {
        case .text, .callout: 10...72
        case .number: 14...64
        case .mosaic: 4...48
        case .highlight: 4...44
        default: 1...16
        }
    }
}

extension NSColor {
    static let yuCapAccent = NSColor(srgbRed: 33 / 255, green: 138 / 255, blue: 238 / 255, alpha: 1)
}
