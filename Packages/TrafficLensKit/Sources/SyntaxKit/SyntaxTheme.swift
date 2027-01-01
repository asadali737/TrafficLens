//
//  SyntaxTheme.swift
//  SyntaxKit
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// Semantic category of a syntax token.
public enum SyntaxTokenKind: String, Sendable, Hashable, CaseIterable {
    /// Object key in a JSON object.
    case key
    /// Quoted string value.
    case string
    /// Numeric literal.
    case number
    /// `true` or `false`.
    case boolean
    /// `null`.
    case null
    /// Structural characters such as braces, brackets, commas and colons.
    case punctuation
}

/// A token range in UTF-16 code units, suitable for `NSTextView` and `NSRange`.
public struct SyntaxToken: Sendable, Hashable {
    /// UTF-16 range of the token in the tokenized text.
    public let range: NSRange
    /// Semantic category used to pick the color.
    public let kind: SyntaxTokenKind

    /// Creates a token.
    /// - Parameters:
    ///   - range: UTF-16 range of the token.
    ///   - kind: Semantic category of the token.
    public init(range: NSRange, kind: SyntaxTokenKind) {
        self.range = range
        self.kind = kind
    }
}

/// Color palette for syntax highlighting, with light and dark variants.
public struct SyntaxTheme: Sendable, Hashable {
    /// Packed 0xRRGGBB color value for a token kind.
    public struct Palette: Sendable, Hashable {
        /// Color for object keys.
        public let key: UInt32
        /// Color for string values.
        public let string: UInt32
        /// Color for numbers.
        public let number: UInt32
        /// Color for booleans.
        public let boolean: UInt32
        /// Color for `null`.
        public let null: UInt32
        /// Color for punctuation.
        public let punctuation: UInt32

        /// Creates a palette from packed 0xRRGGBB values.
        /// - Parameters:
        ///   - key: Color for object keys.
        ///   - string: Color for string values.
        ///   - number: Color for numbers.
        ///   - boolean: Color for booleans.
        ///   - null: Color for `null`.
        ///   - punctuation: Color for punctuation.
        public init(key: UInt32, string: UInt32, number: UInt32, boolean: UInt32, null: UInt32, punctuation: UInt32) {
            self.key = key
            self.string = string
            self.number = number
            self.boolean = boolean
            self.null = null
            self.punctuation = punctuation
        }

        /// Packed color for a token kind.
        /// - Parameter kind: Token category.
        /// - Returns: Packed 0xRRGGBB color value.
        public func color(for kind: SyntaxTokenKind) -> UInt32 {
            switch kind {
            case .key: return key
            case .string: return string
            case .number: return number
            case .boolean: return boolean
            case .null: return null
            case .punctuation: return punctuation
            }
        }
    }

    /// Palette used in light appearance.
    public let light: Palette
    /// Palette used in dark appearance.
    public let dark: Palette

    /// Creates a theme from light and dark palettes.
    /// - Parameters:
    ///   - light: Palette used in light appearance.
    ///   - dark: Palette used in dark appearance.
    public init(light: Palette, dark: Palette) {
        self.light = light
        self.dark = dark
    }

    /// Shared theme used by every syntax-colored view.
    public static let shared = SyntaxTheme(
        light: Palette(
            key: 0x0451A5,
            string: 0xA31515,
            number: 0x0B7A4B,
            boolean: 0x7A3E9D,
            null: 0x6E6E6E,
            punctuation: 0x333333
        ),
        dark: Palette(
            key: 0x9CDCFE,
            string: 0xCE9178,
            number: 0xB5CEA8,
            boolean: 0xC586C0,
            null: 0x9A9A9A,
            punctuation: 0xD4D4D4
        )
    )

    /// Palette for the requested appearance.
    /// - Parameter isDark: Whether dark appearance is active.
    /// - Returns: The matching palette.
    public func palette(isDark: Bool) -> Palette {
        isDark ? dark : light
    }

    /// Packed color for a token kind in the requested appearance.
    /// - Parameters:
    ///   - kind: Token category.
    ///   - isDark: Whether dark appearance is active.
    /// - Returns: Packed 0xRRGGBB color value.
    public func color(for kind: SyntaxTokenKind, isDark: Bool) -> UInt32 {
        palette(isDark: isDark).color(for: kind)
    }
}
