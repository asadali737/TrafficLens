//
//  TextViewRepresentable.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit
import SyntaxKit

/// Syntax highlighting mode applied to a text view.
enum SyntaxHighlighting: Equatable {
    /// No syntax colors; text uses the default label color.
    case none
    /// JSON tokens colored with the shared theme.
    case json
    /// Raw HTTP message tokens colored with the shared theme.
    case rawHTTP
}

/// Text view that reports effective appearance changes so syntax colors can
/// follow light and dark mode.
final class SyntaxTextView: NSTextView {
    /// Called when the view's effective appearance changes.
    var onAppearanceChange: (() -> Void)?

    /// Notifies the owner after the effective appearance changes.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        onAppearanceChange?()
    }
}

/// AppKit text view wrapped for SwiftUI, with optional editing, find support and
/// syntax highlighting.
struct TextViewRepresentable: NSViewRepresentable {
    /// Text displayed in the view.
    let text: String
    /// Whether the user can edit the text.
    var isEditable: Bool = false
    /// Text to search for when `searchToken` changes.
    var searchText: String = ""
    /// Token that triggers a search each time it changes.
    var searchToken: Int = 0
    /// Syntax highlighting applied to the text.
    var highlighting: SyntaxHighlighting = .none

    /// Creates the coordinator that tracks the underlying text view.
    /// - Returns: A new coordinator.
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    /// Creates the scroll view and configures its text view.
    /// - Parameter context: SwiftUI context providing the coordinator.
    /// - Returns: A scroll view containing the configured text view.
    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)
        let textView = SyntaxTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 0), textContainer: container)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        scrollView.documentView = textView
        textView.isEditable = isEditable
        textView.isSelectable = true
        textView.isRichText = false
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.layoutManager?.allowsNonContiguousLayout = true
        textView.string = text
        textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textColor = .labelColor
        textView.backgroundColor = .textBackgroundColor
        let coordinator = context.coordinator
        coordinator.textView = textView
        coordinator.lastToken = searchToken
        coordinator.highlighting = highlighting
        coordinator.installAppearanceObserver(on: textView)
        coordinator.installScrollObserver(on: scrollView)
        coordinator.applyHighlighting(to: textView, text: text, highlighting: highlighting)
        return scrollView
    }

    /// Applies text, search and highlighting changes to the existing text view.
    /// - Parameters:
    ///   - nsView: The scroll view created by `makeNSView(context:)`.
    ///   - context: SwiftUI context providing the coordinator.
    func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let textView = nsView.documentView as? NSTextView else { return }
        let coordinator = context.coordinator
        if textView.string != text {
            textView.string = text
            textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
            textView.textColor = .labelColor
            coordinator.resetHighlighting()
        }
        if coordinator.highlighting != highlighting {
            coordinator.highlighting = highlighting
            coordinator.resetHighlighting()
        }
        coordinator.applyHighlighting(to: textView, text: text, highlighting: highlighting)
        if searchToken != coordinator.lastToken {
            coordinator.lastToken = searchToken
            coordinator.findNext(in: textView, searchText: searchText)
        }
    }

    /// Tears down observers when the representable is dismantled.
    /// - Parameters:
    ///   - nsView: The scroll view being removed.
    ///   - coordinator: Coordinator holding the observers.
    static func dismantleNSView(_ nsView: NSScrollView, coordinator: Coordinator) {
        coordinator.tearDown()
    }

    /// Coordinator that keeps a reference to the text view, applies syntax
    /// colors and runs searches.
    @MainActor
    final class Coordinator: NSObject {
        /// Text view managed by the representable.
        weak var textView: NSTextView?
        /// Last search token that was handled.
        var lastToken = 0
        /// Highlighting mode currently applied.
        var highlighting: SyntaxHighlighting = .none
        /// Text the current highlighting was computed for.
        private var highlightedText: String?
        /// Whether the current highlighting covers the whole text.
        private var highlightedWholeText = false
        /// Whether dark appearance was active for the last applied colors.
        private var appliedDarkAppearance: Bool?
        /// Task tokenizing the text off the main thread.
        private var tokenizeTask: Task<[SyntaxToken], Never>?
        /// Task tokenizing a visible slice of a large body.
        private var largeTask: Task<([SyntaxToken], Bool?, [UInt16]?), Never>?
        /// Cached UTF-16 code units of the highlighted text for large bodies.
        private var utf16Units: [UInt16]?
        /// Tokens produced for the highlighted text.
        private var tokens: [SyntaxToken] = []
        /// Range of the text covered by `tokens`.
        private var tokenizedRange: NSRange?
        /// Range of the text that currently has syntax colors applied.
        private var paintedRange: NSRange?
        /// Range currently being tokenized for a large body.
        private var pendingRange: NSRange?
        /// Whether the text is large enough to color only the visible range.
        private var isLargeText = false
        /// Cached JSON-body detection for a large raw HTTP message.
        private var rawBodyIsJSON: Bool?
        /// Observer for scroll notifications on the text view's clip view.
        private var scrollObserver: NSObjectProtocol?
        /// Observer for frame changes on the text view's clip view.
        private var frameObserver: NSObjectProtocol?

        /// Registers for appearance changes so colors follow light and dark mode.
        /// - Parameter textView: Text view whose appearance is observed.
        func installAppearanceObserver(on textView: NSTextView) {
            guard let syntaxView = textView as? SyntaxTextView else { return }
            syntaxView.onAppearanceChange = { [weak self, weak textView] in
                guard let self, let textView else { return }
                self.reapplyColors(to: textView)
            }
        }

        /// Removes the appearance observer.
        func removeAppearanceObserver() {
            (textView as? SyntaxTextView)?.onAppearanceChange = nil
        }


        /// Removes every observer and cancels pending tokenization.
        func tearDown() {
            tokenizeTask?.cancel()
            tokenizeTask = nil
            largeTask?.cancel()
            largeTask = nil
            removeAppearanceObserver()
            removeScrollObserver()
        }

        /// Registers for scroll notifications so large bodies recolor the newly
        /// visible range.
        /// - Parameter scrollView: Scroll view hosting the text view.
        func installScrollObserver(on scrollView: NSScrollView) {
            scrollView.contentView.postsBoundsChangedNotifications = true
            scrollView.contentView.postsFrameChangedNotifications = true
            scrollObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self, weak textView] _ in
                MainActor.assumeIsolated {
                    guard let self, let textView, self.isLargeText else { return }
                    self.colorVisibleRange(in: textView, text: textView.string, highlighting: self.highlighting)
                }
            }
            frameObserver = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self, weak textView] _ in
                MainActor.assumeIsolated {
                    guard let self, let textView, self.isLargeText else { return }
                    self.colorVisibleRange(in: textView, text: textView.string, highlighting: self.highlighting)
                }
            }
        }

        /// Removes the scroll observer.
        func removeScrollObserver() {
            if let scrollObserver {
                NotificationCenter.default.removeObserver(scrollObserver)
                self.scrollObserver = nil
            }
            if let frameObserver {
                NotificationCenter.default.removeObserver(frameObserver)
                self.frameObserver = nil
            }
        }


        /// Clears cached tokens so the next update recomputes them.
        func resetHighlighting() {
            tokenizeTask?.cancel()
            tokenizeTask = nil
            largeTask?.cancel()
            largeTask = nil
            highlightedText = nil
            highlightedWholeText = false
            tokens = []
            tokenizedRange = nil
            pendingRange = nil
            rawBodyIsJSON = nil
            utf16Units = nil
            if let textView {
                clearColors(in: textView)
            } else {
                paintedRange = nil
            }
        }

        /// Applies syntax colors to the text view, tokenizing off the main
        /// thread when needed.
        /// - Parameters:
        ///   - textView: Text view to color.
        ///   - text: Text currently displayed.
        ///   - highlighting: Highlighting mode to apply.
        func applyHighlighting(to textView: NSTextView, text: String, highlighting: SyntaxHighlighting) {
            guard highlighting != .none else {
                if paintedRange != nil { clearColors(in: textView) }
                return
            }
            let isDark = isDarkAppearance(textView)
            let length = (text as NSString).length
            let large = length > Self.largeTextThreshold
            if highlightedText == text, appliedDarkAppearance == isDark {
                if large, isLargeText, tokenizedRange != nil || pendingRange != nil { return }
                if !large, highlightedWholeText { return }
            }
            if highlightedText == text, appliedDarkAppearance != isDark {
                reapplyColors(to: textView)
                return
            }
            isLargeText = large
            highlightedText = text
            highlightedWholeText = !large
            appliedDarkAppearance = isDark
            tokenizeTask?.cancel()
            if large {
                colorVisibleRange(in: textView, text: text, highlighting: highlighting)
                return
            }
            let mode = highlighting
            let task = Task.detached(priority: .userInitiated) {
                Self.tokenize(text: text, highlighting: mode)
            }
            tokenizeTask = task
            Task { @MainActor [weak self, weak textView] in
                let result = await task.value
                guard !task.isCancelled, let self, let textView else { return }
                self.tokens = result
                self.tokenizedRange = NSRange(location: 0, length: length)
                self.paint(tokens: result, in: textView, isDark: self.isDarkAppearance(textView), range: NSRange(location: 0, length: length))
            }
        }

        /// Re-applies cached tokens with the current appearance colors.
        /// - Parameter textView: Text view to recolor.
        func reapplyColors(to textView: NSTextView) {
            guard highlighting != .none else { return }
            let isDark = isDarkAppearance(textView)
            appliedDarkAppearance = isDark
            if isLargeText {
                colorVisibleRange(in: textView, text: textView.string, highlighting: highlighting, force: true)
                return
            }
            guard let tokenizedRange else { return }
            paint(tokens: tokens, in: textView, isDark: isDark, range: tokenizedRange)
        }

        /// Tokenizes only the visible range of a large body.
        /// - Parameters:
        ///   - textView: Text view to color.
        ///   - text: Text currently displayed.
        ///   - highlighting: Highlighting mode to apply.
        private func colorVisibleRange(in textView: NSTextView, text: String, highlighting: SyntaxHighlighting, force: Bool = false) {
            let layoutManager = textView.layoutManager
            let container = textView.textContainer
            guard let layoutManager, let container else {
                isLargeText = false
                return
            }
            let origin = textView.textContainerOrigin
            let visible = textView.visibleRect.offsetBy(dx: -origin.x, dy: -origin.y)
            layoutManager.ensureLayout(forBoundingRect: visible, in: container)
            let glyphRange = layoutManager.glyphRange(forBoundingRect: visible, in: container)
            let charRange = layoutManager.characterRange(forGlyphRange: glyphRange, actualGlyphRange: nil)
            let length = (text as NSString).length
            let start = max(0, charRange.location - Self.visiblePadding)
            let end = min(length, charRange.location + charRange.length + Self.visiblePadding)
            let padded: NSRange
            if end > start {
                padded = NSRange(location: start, length: end - start)
            } else {
                padded = NSRange(location: 0, length: min(length, Self.visiblePadding * 2))
            }
            if !force, tokenizedRange == padded, paintedRange == padded, pendingRange == nil { return }
            let mode = highlighting
            let isDark = isDarkAppearance(textView)
            if !force, pendingRange == padded, appliedDarkAppearance == isDark { return }
            pendingRange = padded
            let cachedBodyIsJSON = rawBodyIsJSON
            let cachedUnits = utf16Units
            largeTask?.cancel()
            let task = Task.detached(priority: .userInitiated) {
                let units = cachedUnits ?? Array(text.utf16)
                let bodyIsJSON = mode == .rawHTTP ? (cachedBodyIsJSON ?? RawHTTPTokenizer.bodyIsJSON(units: units)) : nil
                let tokens = Self.tokenize(units: units, range: padded, highlighting: mode, bodyIsJSON: bodyIsJSON)
                return (tokens, bodyIsJSON, cachedUnits == nil ? units : nil)
            }
            largeTask = task
            Task { @MainActor [weak self, weak textView] in
                let result = await task.value
                guard !task.isCancelled, let self, let textView else {
                    if let self, self.pendingRange == padded { self.pendingRange = nil }
                    return
                }
                self.pendingRange = nil
                if let units = result.2 { self.utf16Units = units }
                self.rawBodyIsJSON = result.1
                self.tokens = result.0
                self.tokenizedRange = padded
                self.paint(tokens: result.0, in: textView, isDark: isDark, range: padded)
            }
        }

        /// Tokenizes text for a highlighting mode.
        /// - Parameters:
        ///   - text: Text to tokenize.
        ///   - highlighting: Highlighting mode.
        /// - Returns: Tokens in source order.
        nonisolated private static func tokenize(text: String, highlighting: SyntaxHighlighting) -> [SyntaxToken] {
            switch highlighting {
            case .json: return JSONTokenizer.tokenize(text)
            case .rawHTTP: return RawHTTPTokenizer.tokenize(text)
            case .none: return []
            }
        }

        /// Tokenizes a UTF-16 slice for a highlighting mode.
        /// - Parameters:
        ///   - units: UTF-16 code units of the full text.
        ///   - range: Range to tokenize.
        ///   - highlighting: Highlighting mode.
        ///   - bodyIsJSON: Cached raw HTTP JSON-body detection, or `nil` to detect it.
        /// - Returns: Tokens in source order.
        nonisolated private static func tokenize(units: [UInt16], range: NSRange, highlighting: SyntaxHighlighting, bodyIsJSON: Bool?) -> [SyntaxToken] {
            switch highlighting {
            case .json:
                let state = JSONTokenizer.state(units: units, upTo: range.location)
                return JSONTokenizer.tokenize(units: units, range: range, state: state)
            case .rawHTTP:
                return RawHTTPTokenizer.tokenize(units: units, range: range, bodyIsJSON: bodyIsJSON)
            case .none:
                return []
            }
        }

        /// Paints tokens with the theme colors for the current appearance.
        /// - Parameters:
        ///   - tokens: Tokens to paint.
        ///   - textView: Text view to color.
        ///   - isDark: Whether dark appearance is active.
        ///   - range: Range covered by the tokens, or `nil` for the whole text.
        private func paint(tokens: [SyntaxToken], in textView: NSTextView, isDark: Bool, range: NSRange? = nil) {
            guard let layoutManager = textView.layoutManager else { return }
            let length = textView.textStorage?.length ?? 0
            let fullRange = NSRange(location: 0, length: length)
            let targetRange = range ?? fullRange
            for clearRange in [paintedRange, targetRange].compactMap({ $0 }) where clearRange.length > 0 && clearRange.location < length {
                let clamped = NSRange(location: clearRange.location, length: min(clearRange.length, length - clearRange.location))
                layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: clamped)
            }
            let theme = SyntaxTheme.shared
            let colors = Dictionary(uniqueKeysWithValues: SyntaxTokenKind.allCases.map { ($0, theme.appKitColor(for: $0, isDark: isDark)) })
            for token in tokens where token.range.location + token.range.length <= length {
                guard let color = colors[token.kind] else { continue }
                layoutManager.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: token.range)
            }
            paintedRange = targetRange
            if let range {
                layoutManager.invalidateDisplay(forCharacterRange: range)
            }
        }

        /// Clears syntax colors and restores the default text color.
        /// - Parameter textView: Text view to reset.
        private func clearColors(in textView: NSTextView) {
            guard let layoutManager = textView.layoutManager else { return }
            let length = textView.textStorage?.length ?? 0
            if let paintedRange, paintedRange.location < length {
                let clamped = NSRange(location: paintedRange.location, length: min(paintedRange.length, length - paintedRange.location))
                if clamped.length > 0 {
                    layoutManager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: clamped)
                }
            }
            paintedRange = nil
        }

        /// Whether the text view is currently rendered in dark appearance.
        /// - Parameter textView: Text view to inspect.
        /// - Returns: `true` when dark appearance is active.
        private func isDarkAppearance(_ textView: NSTextView) -> Bool {
            textView.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        }

        /// Selects and scrolls to the next case-insensitive match, wrapping to the start.
        /// - Parameters:
        ///   - textView: Text view to search.
        ///   - searchText: Text to find.
        func findNext(in textView: NSTextView, searchText: String) {
            guard !searchText.isEmpty else { return }
            let ns = textView.string as NSString
            let selected = textView.selectedRange()
            let start = min(selected.location + selected.length, ns.length)
            let remaining = NSRange(location: start, length: ns.length - start)
            var found = ns.range(of: searchText, options: [.caseInsensitive], range: remaining)
            if found.location == NSNotFound {
                found = ns.range(of: searchText, options: [.caseInsensitive])
            }
            if found.location != NSNotFound {
                textView.setSelectedRange(found)
                textView.scrollRangeToVisible(found)
                textView.window?.makeFirstResponder(textView)
            }
        }

        /// UTF-16 length above which only the visible range is colored.
        static let largeTextThreshold = 1_000_000
        /// Extra characters colored around the visible range.
        static let visiblePadding = 4_000
    }
}
