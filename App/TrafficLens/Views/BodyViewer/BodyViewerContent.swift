//
//  BodyViewerContent.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit

/// Renders the body in the selected mode, choosing a viewer for the detected
/// format.
struct BodyViewerContent: View {
    /// Detected format of the body.
    let format: BodyFormat
    /// Decoded body bytes.
    let decoded: Data
    /// Value of the `Content-Type` header, used by the multipart viewer.
    let contentType: String?
    /// Presentation mode to render.
    let mode: BodyMode
    /// Text the user is searching for.
    let searchText: String
    /// Counter incremented to advance to the next search match.
    let searchToken: Int
    /// Maximum number of bytes rendered in text modes.
    let textDisplayLimit: Int
    /// Maximum number of bytes rendered in the hex dump.
    let hexDisplayLimit: Int

    /// The view's content.
    var body: some View {
        switch mode {
        case .image:
            BodyImageView(data: decoded)
        case .tree:
            JSONTreeView(data: decoded)
        case .hex:
            TextViewRepresentable(
                text: HexDump.string(from: decoded, limit: hexDisplayLimit),
                searchText: searchText,
                searchToken: searchToken
            )
        case .pretty:
            prettyContent
        }
    }

    /// Content shown in the pretty mode, picked from the detected format.
    @ViewBuilder
    private var prettyContent: some View {
        switch format {
        case .json:
            TextViewRepresentable(
                text: prettyJSON,
                searchText: searchText,
                searchToken: searchToken,
                highlighting: .json
            )
        case .xml:
            TextViewRepresentable(
                text: prettyXML,
                searchText: searchText,
                searchToken: searchToken
            )
        case .html, .text:
            TextViewRepresentable(
                text: BodyText.display(decoded),
                searchText: searchText,
                searchToken: searchToken
            )
        case .form:
            FormDataView(data: decoded)
        case .multipart:
            MultipartView(data: decoded, contentType: contentType)
        case .image:
            BodyImageView(data: decoded)
        case .binary:
            TextViewRepresentable(
                text: HexDump.string(from: decoded, limit: hexDisplayLimit),
                searchText: searchText,
                searchToken: searchToken
            )
        }
    }

    /// Pretty-printed JSON text, falling back to the raw display.
    private var prettyJSON: String {
        format.prettyText(decoded, limit: textDisplayLimit)
    }

    /// Pretty-printed XML text, falling back to the raw display.
    private var prettyXML: String {
        format.prettyText(decoded, limit: textDisplayLimit)
    }
}
