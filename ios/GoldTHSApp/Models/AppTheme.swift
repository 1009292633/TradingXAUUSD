import SwiftUI

/// Centralized design tokens (per swiftui-pro / Apple HIG design guidance).
enum AppTheme {
    static let goldAccent = Color(red: 0.95, green: 0.78, blue: 0.32)
    static let upColor = Color(red: 0.94, green: 0.30, blue: 0.28)
    static let downColor = Color(red: 0.16, green: 0.74, blue: 0.45)

    static let canvasBackground = Color(white: 0.06)
    static let cardBackground = Color(white: 0.11)
    static let cardElevatedBackground = Color(white: 0.15)
    static let capsuleBackground = Color(white: 0.12)

    static let cardCornerRadius: CGFloat = 16
    static let heroCornerRadius: CGFloat = 20
    static let cardPadding: CGFloat = 16
    static let sectionSpacing: CGFloat = 14

    static func biasColor(_ bias: StructureBias) -> Color {
        switch bias {
        case .bullish: return upColor
        case .bearish: return downColor
        case .neutral: return goldAccent
        }
    }
}
