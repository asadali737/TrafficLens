//
//  TextViewRepresentable.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit

struct TextViewRepresentable: NSViewRepresentable {
    let text: String
    var isEditable: Bool = false
    var searchText: String = ""
    var searchToken: Int = 0

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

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

    @MainActor
    final class Coordinator {
        weak var textView: NSTextView?
        var lastToken = 0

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
