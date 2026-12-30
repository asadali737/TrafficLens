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
        if decoded.count > textDisplayLimit {
            return BodyText.display(decoded)
        }
        return JSONPrettyPrinter.pretty(decoded) ?? BodyText.display(decoded)
    }

    private var prettyXML: String {
        if decoded.count > textDisplayLimit {
            return BodyText.display(decoded)
        }
        return XMLPrettyPrinter.pretty(decoded) ?? BodyText.display(decoded)
    }
}
