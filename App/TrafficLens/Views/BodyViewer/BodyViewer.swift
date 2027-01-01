//
//  BodyViewer.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit
import FlowStore
import ProxyCore

/// Shows a message body with a toolbar for switching view modes, searching,
/// copying and exporting.
struct BodyViewer: View {
    /// Stored body payload, or `nil` when the message has no body.
    let storage: BodyStorage?
    /// Value of the `Content-Type` header used to detect the body format.
    let contentType: String?
    /// Value of the `Content-Encoding` header used to decode the body.
    let contentEncoding: String?

    /// Currently selected presentation mode.
    @State private var mode: BodyMode = .pretty
    /// Text the user is searching for in the body.
    @State private var searchText = ""
    /// Counter incremented to advance to the next search match.
    @State private var searchToken = 0

    /// Maximum number of bytes rendered in text modes.
    private let textDisplayLimit = 1_000_000
    /// Maximum number of bytes rendered in the hex dump.
    private let hexDisplayLimit = 64 * 1024

    /// The view's content.
    var body: some View {
        if let storage, let raw = storage.data(), !raw.isEmpty {
            let decoded = decode(raw)
            let format = BodyFormat.detect(contentType: contentType, data: decoded)
            let availableModes = modes(for: format)
            VStack(spacing: 0) {
                BodyViewerToolbar(
                    mode: $mode,
                    searchText: $searchText,
                    searchToken: $searchToken,
                    availableModes: availableModes,
                    decoded: decoded,
                    format: format,
                    textDisplayLimit: textDisplayLimit
                )
                Divider()
                BodyViewerContent(
                    format: format,
                    decoded: decoded,
                    contentType: contentType,
                    mode: mode,
                    searchText: searchText,
                    searchToken: searchToken,
                    textDisplayLimit: textDisplayLimit,
                    hexDisplayLimit: hexDisplayLimit
                )
            }
            .onChange(of: format) { _, newFormat in
                let available = modes(for: newFormat)
                if !available.contains(mode) {
                    mode = available.first ?? .hex
                }
            }
        } else {
            ContentUnavailableView("No Body", systemImage: "doc", description: Text("This message has no body."))
        }
    }

    /// Applies the declared content encoding to the raw body bytes.
    /// - Parameter raw: Body bytes as stored.
    /// - Returns: The decoded bytes, or the original bytes when decoding is not
    ///   possible.
    private func decode(_ raw: Data) -> Data {
        guard let contentEncoding, !contentEncoding.isEmpty else { return raw }
        return BodyDecoder.decode(data: raw, contentEncoding: contentEncoding) ?? raw
    }

    /// Lists the view modes that make sense for a body format.
    /// - Parameter format: The detected body format.
    /// - Returns: Modes offered in the toolbar picker, in display order.
    private func modes(for format: BodyFormat) -> [BodyMode] {
        switch format {
        case .json:
            return [.pretty, .tree, .hex]
        case .image:
            return [.image, .hex]
        case .xml, .html, .form, .multipart, .text:
            return [.pretty, .hex]
        case .binary:
            return [.hex]
        }
    }
}
