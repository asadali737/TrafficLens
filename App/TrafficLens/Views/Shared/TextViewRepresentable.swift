//
//  TextViewRepresentable.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit

/// AppKit text view wrapped for SwiftUI, with optional editing and find support.
struct TextViewRepresentable: NSViewRepresentable {
    /// Text displayed in the view.
    let text: String
    /// Whether the user can edit the text.
    var isEditable: Bool = false
    /// Text to search for when `searchToken` changes.
    var searchText: String = ""
    /// Token that triggers a search each time it changes.
    var searchToken: Int = 0

    /// Creates the coordinator that tracks the underlying text view.
    /// - Returns: A new coordinator.
    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    /// Creates the scroll view and configures its text view.
    /// - Parameter context: SwiftUI context providing the coordinator.
    /// - Returns: A scroll view containing the configured text view.
    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        guard let textView = scrollView.documentView as? NSTextView else { return scrollView }
        textView.isEditable = isEditable
        textView.isSelectable = true
        textView.isRichText = false
        textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textContainerInset = NSSize(width: 6, height: 6)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.string = text
        textView.textColor = .labelColor
        textView.backgroundColor = .textBackgroundColor
        context.coordinator.textView = textView
        context.coordinator.lastToken = searchToken
        return scrollView
    }

    /// Applies text and search changes to the existing text view.
    /// - Parameters:
    ///   - nsView: The scroll view created by `makeNSView(context:)`.
    ///   - context: SwiftUI context providing the coordinator.
    func updateNSView(_ nsView: NSScrollView, context: Context) {
        guard let textView = nsView.documentView as? NSTextView else { return }
        if textView.string != text {
            textView.string = text
        }
        if searchToken != context.coordinator.lastToken {
            context.coordinator.lastToken = searchToken
            context.coordinator.findNext(in: textView, searchText: searchText)
        }
    }

    /// Coordinator that keeps a reference to the text view and runs searches.
    @MainActor
    final class Coordinator {
        /// Text view managed by the representable.
        weak var textView: NSTextView?
        /// Last search token that was handled.
        var lastToken = 0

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
    }
}
