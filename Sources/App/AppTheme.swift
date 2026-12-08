import SwiftUI

enum AppTheme: String, CaseIterable, Identifiable {
    case pitchBlack
    case dark
    case light

    static let defaultsKey = "appTheme"

    static var current: AppTheme {
        UserDefaults.standard.string(forKey: defaultsKey).flatMap(AppTheme.init(rawValue:)) ?? .dark
    }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pitchBlack: return "Pitch Black"
        case .dark: return "Dark"
        case .light: return "Light"
        }
    }

    var systemImage: String {
        switch self {
        case .pitchBlack: return "moon.circle.fill"
        case .dark: return "moon.fill"
        case .light: return "sun.max.fill"
        }
    }

    var usesBlackBackground: Bool {
        self == .pitchBlack
    }

    var appearance: NSAppearance? {
        NSAppearance(named: self == .light ? .aqua : .darkAqua)
    }

    static func applyCurrent() {
        let theme = current
        guard NSApp.appearance?.name != theme.appearance?.name else { return }
        NSApp.appearance = theme.appearance
    }
}

enum SurfaceStyle {
    case sidebar
    case content
}

private struct ThemedSurface: ViewModifier {
    let style: SurfaceStyle
    @AppStorage(AppTheme.defaultsKey) private var theme: AppTheme = .dark

    @ViewBuilder
    func body(content: Content) -> some View {
        if theme.usesBlackBackground {
            content.background(Color.black.ignoresSafeArea())
        } else if style == .sidebar {
            content.background(.regularMaterial)
        } else {
            content
        }
    }
}

extension View {
    func surface(_ style: SurfaceStyle) -> some View {
        modifier(ThemedSurface(style: style))
    }
}
