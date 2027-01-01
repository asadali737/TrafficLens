//
//  SyntaxThemeColors.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit
import SyntaxKit

extension SyntaxTheme {
    /// SwiftUI color for a token kind in the requested appearance.
    /// - Parameters:
    ///   - kind: Token category.
    ///   - isDark: Whether dark appearance is active.
    /// - Returns: The matching color.
    func swiftUIColor(for kind: SyntaxTokenKind, isDark: Bool) -> Color {
        Color(nsColor: appKitColor(for: kind, isDark: isDark))
    }

    /// AppKit color for a token kind in the requested appearance.
    /// - Parameters:
    ///   - kind: Token category.
    ///   - isDark: Whether dark appearance is active.
    /// - Returns: The matching color.
    func appKitColor(for kind: SyntaxTokenKind, isDark: Bool) -> NSColor {
        let value = color(for: kind, isDark: isDark)
        return NSColor(
            srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
            green: CGFloat((value >> 8) & 0xFF) / 255,
            blue: CGFloat(value & 0xFF) / 255,
            alpha: 1
        )
    }
}
