import SwiftUI
import AppKit
import FlowStore
import ProxyCore

struct BodyViewer: View {
    let storage: BodyStorage?
    let contentType: String?
    let contentEncoding: String?

    @State private var mode: BodyMode = .pretty
    @State private var searchText = ""
    @State private var searchToken = 0

    private let textDisplayLimit = 1_000_000
    private let hexDisplayLimit = 64 * 1024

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
                    format: format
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
                if !modes(for: newFormat).contains(mode) {
                    mode = .pretty
                }
            }
        } else {
            ContentUnavailableView("No Body", systemImage: "doc", description: Text("This message has no body."))
        }
    }

    private func decode(_ raw: Data) -> Data {
        guard let contentEncoding, !contentEncoding.isEmpty else { return raw }
        return BodyDecoder.decode(data: raw, contentEncoding: contentEncoding) ?? raw
    }

    private func modes(for format: BodyFormat) -> [BodyMode] {
        switch format {
        case .json:
            return [.pretty, .tree, .hex]
        case .image:
            return [.pretty, .hex]
        case .xml, .html, .form, .multipart, .text:
            return [.pretty, .hex]
        case .binary:
            return [.hex]
        }
    }
}
