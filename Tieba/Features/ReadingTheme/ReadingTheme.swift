import SwiftUI
import Observation

enum ReadingTheme: String, CaseIterable, Identifiable, Hashable {
    case system
    case light
    case dark

    static let defaultTheme: Self = .light

    var id: Self { self }

    var title: String {
        switch self {
        case .system: "跟随系统"
        case .light: "护眼浅色"
        case .dark: "深色阅读"
        }
    }

    var systemImage: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max"
        case .dark: "moon"
        }
    }

    var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var palette: ReadingThemePalette {
        switch self {
        case .system: .system
        case .light: .light
        case .dark: .dark
        }
    }
}

struct ReadingThemePalette {
    let pageBackground: Color
    let surface: Color
    let selectedSurface: Color
    let primaryText: Color
    let secondaryText: Color
    let tertiaryText: Color
    let separator: Color
    let accent: Color
    let placeholder: Color

    /// 跟随系统只切换护眼浅色和深色阅读两套 palette，不再使用第三套系统语义色。
    static let system = Self(
        pageBackground: adaptive(light: (0.957, 0.945, 0.910), dark: (0.106, 0.118, 0.106)),
        surface: adaptive(light: (0.988, 0.980, 0.949), dark: (0.145, 0.161, 0.145)),
        selectedSurface: adaptive(light: (0.882, 0.918, 0.882), dark: (0.188, 0.251, 0.212)),
        primaryText: adaptive(light: (0.176, 0.188, 0.173), dark: (0.914, 0.918, 0.890)),
        secondaryText: adaptive(light: (0.322, 0.345, 0.314), dark: (0.678, 0.706, 0.667)),
        tertiaryText: adaptive(light: (0.408, 0.431, 0.400), dark: (0.549, 0.584, 0.545)),
        separator: adaptive(light: (0.835, 0.827, 0.784), dark: (0.235, 0.267, 0.239)),
        accent: adaptive(light: (0.310, 0.447, 0.365), dark: (0.576, 0.722, 0.620)),
        placeholder: adaptive(light: (0.855, 0.847, 0.812), dark: (0.227, 0.259, 0.235))
    )

    static let light = Self(
        pageBackground: Color(red: 0.957, green: 0.945, blue: 0.910),
        surface: Color(red: 0.988, green: 0.980, blue: 0.949),
        selectedSurface: Color(red: 0.882, green: 0.918, blue: 0.882),
        primaryText: Color(red: 0.176, green: 0.188, blue: 0.173),
        secondaryText: Color(red: 0.322, green: 0.345, blue: 0.314),
        tertiaryText: Color(red: 0.408, green: 0.431, blue: 0.400),
        separator: Color(red: 0.835, green: 0.827, blue: 0.784),
        accent: Color(red: 0.310, green: 0.447, blue: 0.365),
        placeholder: Color(red: 0.855, green: 0.847, blue: 0.812)
    )

    static let dark = Self(
        pageBackground: Color(red: 0.106, green: 0.118, blue: 0.106),
        surface: Color(red: 0.145, green: 0.161, blue: 0.145),
        selectedSurface: Color(red: 0.188, green: 0.251, blue: 0.212),
        primaryText: Color(red: 0.914, green: 0.918, blue: 0.890),
        secondaryText: Color(red: 0.678, green: 0.706, blue: 0.667),
        tertiaryText: Color(red: 0.549, green: 0.584, blue: 0.545),
        separator: Color(red: 0.235, green: 0.267, blue: 0.239),
        accent: Color(red: 0.576, green: 0.722, blue: 0.620),
        placeholder: Color(red: 0.227, green: 0.259, blue: 0.235)
    )

    private static func adaptive(
        light: (Double, Double, Double),
        dark: (Double, Double, Double)
    ) -> Color {
        Color(uiColor: UIColor { traits in
            let rgb = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat(rgb.0),
                green: CGFloat(rgb.1),
                blue: CGFloat(rgb.2),
                alpha: 1
            )
        })
    }
}

@Observable
final class ReadingThemeStore {
    static let storageKey = "tieba.reading-theme"
    static let autoOriginalStorageKey = "tieba.reading.auto-original-images"

    private let defaults: UserDefaults
    private(set) var theme: ReadingTheme
    private(set) var autoLoadOriginalImages: Bool

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let storedValue = defaults.string(forKey: Self.storageKey)
        self.theme = ReadingTheme(rawValue: storedValue ?? "") ?? ReadingTheme.defaultTheme
        self.autoLoadOriginalImages = defaults.bool(forKey: Self.autoOriginalStorageKey)
    }

    func setAutoLoadOriginalImages(_ enabled: Bool) {
        autoLoadOriginalImages = enabled
        defaults.set(enabled, forKey: Self.autoOriginalStorageKey)
    }

    func setTheme(_ theme: ReadingTheme) {
        guard self.theme != theme else {
            defaults.set(theme.rawValue, forKey: Self.storageKey)
            return
        }
        self.theme = theme
        defaults.set(theme.rawValue, forKey: Self.storageKey)
    }
}

private struct ReadingThemeStoreEnvironmentKey: EnvironmentKey {
    static let defaultValue = ReadingThemeStore()
}

extension EnvironmentValues {
    var readingThemeStore: ReadingThemeStore {
        get { self[ReadingThemeStoreEnvironmentKey.self] }
        set { self[ReadingThemeStoreEnvironmentKey.self] = newValue }
    }
}

extension View {
    func readingListAppearance(_ theme: ReadingTheme) -> some View {
        scrollContentBackground(.hidden)
            .background(theme.palette.pageBackground)
            .listRowBackground(theme.palette.surface)
    }
}
