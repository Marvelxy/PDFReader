import AppKit
import SwiftUI

/// App-wide appearance themes.
///
/// Keeps the old Light / Dark behaviors and adds curated themes modeled on
/// popular VS Code themes (https://vscodethemes.com/): GitHub Light,
/// Solarized Light, Monokai Pro, One Dark Pro, Dracula and Tokyo Night.
public enum AppTheme: String, CaseIterable, Identifiable, Codable {
    case system
    case light
    case dark
    case monokaiLight
    case monokaiDark
    case monokaiPro
    case darkPro
    case githubLight
    case solarizedLight
    case oneDarkPro
    case dracula
    case tokyoNight

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        case .monokaiLight: return "Monokai Light"
        case .monokaiDark: return "Monokai Dark"
        case .monokaiPro: return "Monokai Pro"
        case .darkPro: return "Dark Pro"
        case .githubLight: return "GitHub Light"
        case .solarizedLight: return "Solarized Light"
        case .oneDarkPro: return "One Dark Pro"
        case .dracula: return "Dracula"
        case .tokyoNight: return "Tokyo Night"
        }
    }

    public var symbolName: String {
        switch self {
        case .system: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        case .monokaiLight: return "sunrise"
        case .monokaiDark: return "moon.stars"
        case .monokaiPro: return "paintpalette"
        case .darkPro: return "moon.fill"
        case .githubLight: return "sun.min"
        case .solarizedLight: return "sun.haze"
        case .oneDarkPro: return "moon.circle"
        case .dracula: return "moon.zzz"
        case .tokyoNight: return "sparkles"
        }
    }

    public var tooltip: String {
        switch self {
        case .system: return "Follow system appearance"
        case .light: return "Light theme"
        case .dark: return "Dark theme"
        case .monokaiLight: return "Monokai Light — warm paper, pink accent"
        case .monokaiDark: return "Monokai Dark — classic Monokai editor background"
        case .monokaiPro: return "Monokai Pro — dim gray background, pink accent"
        case .darkPro: return "Dark Pro — true-black contrast theme"
        case .githubLight: return "GitHub Light — clean white with blue accent"
        case .solarizedLight: return "Solarized Light — cream paper, calm blue accent"
        case .oneDarkPro: return "One Dark Pro — Atom One Dark palette"
        case .dracula: return "Dracula — deep purple-gray with violet accent"
        case .tokyoNight: return "Tokyo Night — navy night with blue accent"
        }
    }

    /// Nil means "follow system".
    public var preferredColorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light, .monokaiLight, .githubLight, .solarizedLight: return .light
        case .dark, .monokaiDark, .monokaiPro, .darkPro, .oneDarkPro, .dracula, .tokyoNight: return .dark
        }
    }

    /// Paper color for PDF pages in dark themes. Nil keeps pages white.
    public var darkPaper: NSColor? {
        switch self {
        case .system, .light, .monokaiLight, .githubLight, .solarizedLight:
            return nil
        case .dark: return NSColor(srgbRed: 0.12, green: 0.12, blue: 0.12, alpha: 1)
        case .monokaiDark: return NSColor(srgbRed: 0.15, green: 0.16, blue: 0.13, alpha: 1)
        case .monokaiPro: return NSColor(srgbRed: 0.176, green: 0.165, blue: 0.180, alpha: 1)
        case .darkPro: return NSColor(srgbRed: 0.04, green: 0.04, blue: 0.05, alpha: 1)
        case .oneDarkPro: return NSColor(srgbRed: 0.16, green: 0.17, blue: 0.20, alpha: 1)
        case .dracula: return NSColor(srgbRed: 0.16, green: 0.16, blue: 0.21, alpha: 1)
        case .tokyoNight: return NSColor(srgbRed: 0.10, green: 0.11, blue: 0.15, alpha: 1)
        }
    }

    /// Whether PDF pages should render dark. This is the same as having a
    /// paper color, so the theme table is only written once.
    public var invertsPages: Bool { darkPaper != nil }

    public var accent: Color {
        switch self {
        case .system, .light, .dark: return .accentColor
        case .monokaiLight: return Color(red: 0.97, green: 0.15, blue: 0.45)
        case .monokaiDark: return Color(red: 0.65, green: 0.89, blue: 0.18)
        case .monokaiPro: return Color(red: 1.0, green: 0.38, blue: 0.53)
        case .darkPro: return Color(red: 1.0, green: 0.62, blue: 0.04)
        case .githubLight: return Color(red: 0.04, green: 0.41, blue: 0.85)
        case .solarizedLight: return Color(red: 0.15, green: 0.55, blue: 0.82)
        case .oneDarkPro: return Color(red: 0.38, green: 0.69, blue: 0.94)
        case .dracula: return Color(red: 0.74, green: 0.58, blue: 0.98)
        case .tokyoNight: return Color(red: 0.48, green: 0.64, blue: 0.97)
        }
    }

    /// Window background used behind the viewer / welcome screen.
    public var windowBackground: Color {
        switch self {
        case .system, .light, .dark: return Color(nsColor: .windowBackgroundColor)
        case .monokaiLight: return Color(red: 0.98, green: 0.96, blue: 0.92)
        case .monokaiDark: return Color(red: 0.15, green: 0.16, blue: 0.13)
        case .monokaiPro: return Color(red: 0.176, green: 0.165, blue: 0.180)
        case .darkPro: return Color.black
        case .githubLight: return .white
        case .solarizedLight: return Color(red: 0.99, green: 0.96, blue: 0.89)
        case .oneDarkPro: return Color(red: 0.16, green: 0.17, blue: 0.20)
        case .dracula: return Color(red: 0.16, green: 0.16, blue: 0.21)
        case .tokyoNight: return Color(red: 0.10, green: 0.11, blue: 0.15)
        }
    }

    /// Sidebar / status-bar background.
    public var chromeBackground: Color {
        switch self {
        case .system, .light, .dark:
            return Color(nsColor: .controlBackgroundColor)
        case .monokaiLight: return Color(red: 0.94, green: 0.92, blue: 0.84)
        case .monokaiDark: return Color(red: 0.12, green: 0.12, blue: 0.11)
        case .monokaiPro: return Color(red: 0.133, green: 0.122, blue: 0.133)
        case .darkPro: return Color(red: 0.04, green: 0.04, blue: 0.05)
        case .githubLight: return Color(red: 0.96, green: 0.97, blue: 0.98)
        case .solarizedLight: return Color(red: 0.93, green: 0.91, blue: 0.84)
        case .oneDarkPro: return Color(red: 0.13, green: 0.14, blue: 0.17)
        case .dracula: return Color(red: 0.13, green: 0.13, blue: 0.17)
        case .tokyoNight: return Color(red: 0.09, green: 0.09, blue: 0.13)
        }
    }
}
