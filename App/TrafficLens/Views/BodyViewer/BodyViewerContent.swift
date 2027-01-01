//
//  BodyViewerContent.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit

struct BodyViewerContent: View {
    let format: BodyFormat
    let decoded: Data
    let contentType: String?
    let mode: BodyMode
    let searchText: String
    let searchToken: Int
    let textDisplayLimit: Int
    let hexDisplayLimit: Int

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

    @ViewBuilder
    private var prettyContent: some View {
        switch format {
        case .json:
            TextViewRepresentable(
                text: prettyJSON,
                searchText: searchText,
                searchToken: searchToken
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

    private var prettyJSON: String {
        format.prettyText(decoded, limit: textDisplayLimit)
    }

    private var prettyXML: String {
        format.prettyText(decoded, limit: textDisplayLimit)
    }
}
