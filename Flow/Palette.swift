import SwiftUI

/// FlowPalettes and PaletteColors expand the same Android seeds for each variant.
struct FlowPalette: Decodable, Identifiable {
    let id: String
    let name: String
    let light: [String: String]
    let dark: [String: String]
    let amoled: [String: String]

    static let all: [FlowPalette] = {
        guard let data = AndroidFlow.call("flowThemes", input: "") else { return [] }
        return (try? JSONDecoder().decode([FlowPalette].self, from: data)) ?? []
    }()

    static func colors(id: String, black: Bool) -> ThemeColors {
        let palette = all.first { $0.id == id } ?? all.first
        return ThemeColors(light: palette?.light ?? [:], dark: (black ? palette?.amoled : palette?.dark) ?? [:])
    }
}

struct ThemeColors {
    let light: [String: String]
    let dark: [String: String]

    private func color(_ key: String, fallback: UIColor) -> Color {
        Color(uiColor: UIColor { traits in
            let values = traits.userInterfaceStyle == .dark ? dark : light
            guard let code = values[key], let rgb = UInt32(code.dropFirst(), radix: 16) else {
                return fallback.resolvedColor(with: traits)
            }
            return UIColor(red: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }

    var primary: Color { color("primary", fallback: .systemRed) }
    var onPrimary: Color { color("onPrimary", fallback: .white) }
    var background: Color { color("background", fallback: .systemBackground) }
    var surfaceHigh: Color { color("surfaceContainerHigh", fallback: .tertiarySystemBackground) }
    var surfaceHighest: Color { color("surfaceContainerHighest", fallback: .tertiarySystemFill) }
    var primaryContainer: Color { primary.opacity(0.28) }
    var surface: Color { color("surfaceContainer", fallback: .secondarySystemBackground) }
    var label: Color { color("onSurface", fallback: .label) }
    var subtle: Color { color("onSurfaceVariant", fallback: .secondaryLabel) }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = ThemeColors(light: [:], dark: [:])
}

extension EnvironmentValues {
    var flowColors: ThemeColors {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}
