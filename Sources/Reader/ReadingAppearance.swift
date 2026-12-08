import AppKit
import CoreImage

enum Prefs {
    static let mode = "readingMode"
    static let brightness = "pageBrightness"
    static let contrast = "pageContrast"
}

struct PageAdjustments: Equatable {
    var brightness: Double = 0
    var contrast: Double = 1

    var isNeutral: Bool {
        abs(brightness) < 0.005 && abs(contrast - 1) < 0.005
    }

    var key: String {
        String(format: "b%.2f|c%.2f", brightness, contrast)
    }
}

enum ReadingMode: String, CaseIterable, Identifiable {
    case auto, light, dark, night, sepia

    var id: String { rawValue }

    var title: String {
        switch self {
        case .auto: return "Match System"
        case .light: return "Light (Original)"
        case .dark: return "Dark (Smart Invert)"
        case .night: return "Night (Soft Contrast)"
        case .sepia: return "Sepia"
        }
    }

    static func toggled(from mode: ReadingMode, systemDark: Bool) -> ReadingMode {
        ReadingAppearance.resolve(mode: mode, systemDark: systemDark, blackBackground: false, adjustments: PageAdjustments()).isDark ? .light : .dark
    }
}

struct ReadingAppearance {
    let key: String
    let filters: [CIFilter]
    let gapColor: NSColor
    let isDark: Bool

    static func resolve(mode: ReadingMode, systemDark: Bool, blackBackground: Bool,
                        adjustments: PageAdjustments) -> ReadingAppearance {
        let base = baseAppearance(mode: mode, systemDark: systemDark, blackBackground: blackBackground)
        guard !adjustments.isNeutral else { return base }

        let controls = CIFilter(name: "CIColorControls")!
        controls.setValue(adjustments.brightness, forKey: kCIInputBrightnessKey)
        controls.setValue(adjustments.contrast, forKey: kCIInputContrastKey)
        controls.setValue(1.0, forKey: kCIInputSaturationKey)
        return ReadingAppearance(key: base.key + "|" + adjustments.key,
                                 filters: base.filters + gammaWrapped([controls]),
                                 gapColor: base.gapColor, isDark: base.isDark)
    }

    private static func baseAppearance(mode: ReadingMode, systemDark: Bool, blackBackground: Bool) -> ReadingAppearance {
        let effective: ReadingMode = mode == .auto ? (systemDark ? .dark : .light) : mode

        switch effective {
        case .auto, .light:
            return ReadingAppearance(key: blackBackground ? "light|black" : "light", filters: [],
                                     gapColor: blackBackground ? .black : .underPageBackgroundColor, isDark: false)

        case .dark:
            return smartInvert(key: "dark", low: 0.11, high: 0.90, gap: 0.88)

        case .night:
            return mapped(key: "night",
                          background: NSColor(hex: "#1E1F22")!,
                          text: NSColor(hex: "#D4D4D4")!,
                          gap: 0.88)

        case .sepia:
            return mapped(key: "sepia",
                          background: NSColor(hex: "#F4ECD8")!,
                          text: NSColor(hex: "#4A3B2A")!,
                          gap: 0.80)
        }
    }

    private static func mapped(key: String, background: NSColor, text: NSColor, gap: CGFloat) -> ReadingAppearance {
        let b = background.usingColorSpace(.sRGB) ?? background
        let t = text.usingColorSpace(.sRGB) ?? text
        let luma: (r: CGFloat, g: CGFloat, b: CGFloat) = (0.2126, 0.7152, 0.0722)
        let chroma: CGFloat = 1.0

        func row(_ delta: CGFloat, channel: Int) -> CIVector {
            let k = delta - chroma
            return CIVector(
                x: k * luma.r + (channel == 0 ? chroma : 0),
                y: k * luma.g + (channel == 1 ? chroma : 0),
                z: k * luma.b + (channel == 2 ? chroma : 0),
                w: 0
            )
        }

        let matrix = CIFilter(name: "CIColorMatrix")!
        matrix.setValue(row(b.redComponent - t.redComponent, channel: 0), forKey: "inputRVector")
        matrix.setValue(row(b.greenComponent - t.greenComponent, channel: 1), forKey: "inputGVector")
        matrix.setValue(row(b.blueComponent - t.blueComponent, channel: 2), forKey: "inputBVector")
        matrix.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
        matrix.setValue(CIVector(x: t.redComponent, y: t.greenComponent, z: t.blueComponent, w: 0),
                        forKey: "inputBiasVector")

        let backgroundLuma = luma.r * b.redComponent + luma.g * b.greenComponent + luma.b * b.blueComponent
        return ReadingAppearance(key: key, filters: gammaWrapped([matrix]),
                                 gapColor: NSColor(white: gap, alpha: 1), isDark: backgroundLuma < 0.5)
    }

    private static func smartInvert(key: String, low: CGFloat, high: CGFloat, gap: CGFloat) -> ReadingAppearance {
        let invert = CIFilter(name: "CIColorInvert")!
        let hue = CIFilter(name: "CIHueAdjust")!
        hue.setValue(Float.pi, forKey: kCIInputAngleKey)
        return ReadingAppearance(key: key, filters: gammaWrapped([invert, hue, levels(low: low, high: high)]),
                                 gapColor: NSColor(white: gap, alpha: 1), isDark: true)
    }

    private static func levels(low: CGFloat, high: CGFloat) -> CIFilter {
        let s = high - low
        let m = CIFilter(name: "CIColorMatrix")!
        m.setValue(CIVector(x: s, y: 0, z: 0, w: 0), forKey: "inputRVector")
        m.setValue(CIVector(x: 0, y: s, z: 0, w: 0), forKey: "inputGVector")
        m.setValue(CIVector(x: 0, y: 0, z: s, w: 0), forKey: "inputBVector")
        m.setValue(CIVector(x: 0, y: 0, z: 0, w: 1), forKey: "inputAVector")
        m.setValue(CIVector(x: low, y: low, z: low, w: 0), forKey: "inputBiasVector")
        return m
    }

    private static func gammaWrapped(_ filters: [CIFilter]) -> [CIFilter] {
        [CIFilter(name: "CILinearToSRGBToneCurve")!] + filters + [CIFilter(name: "CISRGBToneCurveToLinear")!]
    }
}

extension NSColor {
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255,
                  green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255,
                  alpha: 1)
    }
}
