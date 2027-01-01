import CoreText
import SwiftUI

enum Palette {
    static let black = Color(hex: 0x000000)
    static let graphite = Color(hex: 0x1C2125)
    static let rime = Color(hex: 0x58626A)
    static let steel = Color(hex: 0x8D979E)
    static let frost = Color(hex: 0xE4EDF2)
    static let amber = Color(hex: 0xF2A33A)
    static let orange = Color(hex: 0xF28C28)
}

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

enum Typeface {
    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle = .largeTitle) -> Font {
        .custom("BarlowSemiCondensed-Medium", size: size, relativeTo: style)
    }

    static func text(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom("Barlow-Medium", size: size, relativeTo: style)
    }

    static func body(_ size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom("Barlow-Regular", size: size, relativeTo: style)
    }

    static func register() {
        for url in Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [] {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}

enum Metrics {
    static let margin: CGFloat = 24
    static let plate: CGFloat = 6
    static let finGap: CGFloat = 2
    static let finMax: CGFloat = 12
    static let key: CGFloat = 56
    static let target: CGFloat = 44
}
