import AppKit
import SwiftUI

enum VisualTheme: String, CaseIterable, Identifiable {
    case matteDark = "Oscuro Mate"
    case neon = "Neón"
    case glass = "Cristal"
    case retro = "Retro"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .matteDark: return "moon.fill"
        case .neon: return "sparkles"
        case .glass: return "drop.halffull"
        case .retro: return "terminal.fill"
        }
    }

    // MARK: - 3D Scene Atmosphere
    var sceneBackgroundNSColor: NSColor {
        switch self {
        case .matteDark: return NSColor(calibratedRed: 0.07, green: 0.08, blue: 0.10, alpha: 1.0)
        case .neon: return NSColor(calibratedRed: 0.03, green: 0.04, blue: 0.08, alpha: 1.0)
        case .glass: return NSColor(calibratedRed: 0.08, green: 0.11, blue: 0.16, alpha: 1.0)
        case .retro: return NSColor(calibratedRed: 0.03, green: 0.06, blue: 0.04, alpha: 1.0)
        }
    }

    var wantsBloom: Bool {
        self == .neon || self == .retro
    }

    var bloomIntensity: CGFloat {
        switch self {
        case .neon: return 0.24
        case .retro: return 0.14
        case .matteDark, .glass: return 0.0
        }
    }

    var primaryAccentNSColor: NSColor {
        switch self {
        case .matteDark: return NSColor(calibratedRed: 0.56, green: 0.66, blue: 0.78, alpha: 1.0)
        case .neon: return NSColor(calibratedRed: 0.22, green: 0.86, blue: 1.0, alpha: 1.0)
        case .glass: return NSColor(calibratedRed: 0.72, green: 0.86, blue: 0.98, alpha: 1.0)
        case .retro: return NSColor(calibratedRed: 0.28, green: 0.92, blue: 0.48, alpha: 1.0)
        }
    }

    var secondaryAccentNSColor: NSColor {
        switch self {
        case .matteDark: return NSColor(calibratedRed: 0.74, green: 0.58, blue: 0.44, alpha: 1.0)
        case .neon: return NSColor(calibratedRed: 0.94, green: 0.30, blue: 0.76, alpha: 1.0)
        case .glass: return NSColor(calibratedRed: 0.88, green: 0.93, blue: 1.0, alpha: 1.0)
        case .retro: return NSColor(calibratedRed: 0.95, green: 0.74, blue: 0.24, alpha: 1.0)
        }
    }

    var gridLineNSColor: NSColor {
        switch self {
        case .matteDark: return NSColor(calibratedWhite: 0.44, alpha: 0.26)
        case .neon: return NSColor(calibratedRed: 0.20, green: 0.72, blue: 1.0, alpha: 0.34)
        case .glass: return NSColor(calibratedRed: 0.70, green: 0.84, blue: 0.96, alpha: 0.24)
        case .retro: return NSColor(calibratedRed: 0.22, green: 0.82, blue: 0.42, alpha: 0.32)
        }
    }

    var tunnelRibNSColor: NSColor {
        switch self {
        case .matteDark: return NSColor(calibratedWhite: 0.42, alpha: 0.20)
        case .neon: return NSColor(calibratedRed: 0.24, green: 0.75, blue: 1.0, alpha: 0.36)
        case .glass: return NSColor(calibratedRed: 0.78, green: 0.88, blue: 0.98, alpha: 0.22)
        case .retro: return NSColor(calibratedRed: 0.24, green: 0.85, blue: 0.44, alpha: 0.30)
        }
    }

    var cardOpacity: CGFloat {
        self == .glass ? 0.84 : 1.0
    }

    var useMonospaceFont: Bool {
        self == .retro
    }

    func categoryAccent(for category: FileCategory) -> NSColor {
        switch self {
        case .matteDark:
            return category.accentNSColor
        case .neon:
            switch category {
            case .folder: return NSColor(calibratedRed: 0.22, green: 0.85, blue: 1.0, alpha: 1.0)
            case .image: return NSColor(calibratedRed: 1.0, green: 0.34, blue: 0.74, alpha: 1.0)
            case .pdf: return NSColor(calibratedRed: 1.0, green: 0.38, blue: 0.34, alpha: 1.0)
            case .code: return NSColor(calibratedRed: 0.24, green: 0.96, blue: 0.72, alpha: 1.0)
            case .text: return NSColor(calibratedRed: 0.62, green: 0.76, blue: 1.0, alpha: 1.0)
            case .audio: return NSColor(calibratedRed: 0.74, green: 0.44, blue: 1.0, alpha: 1.0)
            case .video: return NSColor(calibratedRed: 1.0, green: 0.64, blue: 0.24, alpha: 1.0)
            case .archive: return NSColor(calibratedRed: 0.98, green: 0.82, blue: 0.26, alpha: 1.0)
            case .app: return NSColor(calibratedRed: 0.44, green: 0.62, blue: 1.0, alpha: 1.0)
            case .other: return NSColor(calibratedRed: 0.64, green: 0.72, blue: 0.84, alpha: 1.0)
            }
        case .glass:
            switch category {
            case .folder: return NSColor(calibratedRed: 0.64, green: 0.82, blue: 0.98, alpha: 1.0)
            case .image: return NSColor(calibratedRed: 0.90, green: 0.72, blue: 0.84, alpha: 1.0)
            case .pdf: return NSColor(calibratedRed: 0.94, green: 0.68, blue: 0.68, alpha: 1.0)
            case .code: return NSColor(calibratedRed: 0.64, green: 0.90, blue: 0.82, alpha: 1.0)
            default: return NSColor(calibratedRed: 0.78, green: 0.86, blue: 0.95, alpha: 1.0)
            }
        case .retro:
            switch category {
            case .folder: return NSColor(calibratedRed: 0.28, green: 0.94, blue: 0.48, alpha: 1.0)
            case .pdf, .archive, .video: return NSColor(calibratedRed: 0.95, green: 0.74, blue: 0.24, alpha: 1.0)
            default: return NSColor(calibratedRed: 0.42, green: 0.88, blue: 0.56, alpha: 1.0)
            }
        }
    }

    // MARK: - SwiftUI Chrome Colors
    var canvasColor: Color { Color(nsColor: sceneBackgroundNSColor) }

    var panelColor: Color {
        switch self {
        case .matteDark: return Color(red: 0.085, green: 0.095, blue: 0.115)
        case .neon: return Color(red: 0.045, green: 0.055, blue: 0.105)
        case .glass: return Color(red: 0.10, green: 0.135, blue: 0.195)
        case .retro: return Color(red: 0.035, green: 0.075, blue: 0.045)
        }
    }

    var toolbarColor: Color {
        switch self {
        case .matteDark: return Color(red: 0.095, green: 0.105, blue: 0.125)
        case .neon: return Color(red: 0.055, green: 0.07, blue: 0.13)
        case .glass: return Color(red: 0.115, green: 0.155, blue: 0.22)
        case .retro: return Color(red: 0.04, green: 0.09, blue: 0.055)
        }
    }

    var accentColor: Color { Color(nsColor: primaryAccentNSColor) }
}
