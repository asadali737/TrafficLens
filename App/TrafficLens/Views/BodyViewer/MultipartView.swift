//
//  MultipartView.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI

struct MultipartView: View {
    let data: Data
    let contentType: String?

    var body: some View {
        let parts = parseParts()
        if parts.isEmpty {
            ContentUnavailableView("No Multipart Parts", systemImage: "square.stack.3d.up")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(parts) { part in
                        VStack(alignment: .leading, spacing: 4) {
                            // Identical duplicate headers are legal, so index identity
                            // is correct for this immutable snapshot.
                            ForEach(Array(part.headers.enumerated()), id: \.offset) { _, header in
                                Text("\(header.name): \(header.value)")
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                            Divider()
                            if let text = String(data: part.body, encoding: .utf8), !part.body.contains(0) {
                                Text(text)
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                            } else if let image = NSImage(data: part.body) {
                                Image(nsImage: image)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: 300, maxHeight: 300)
                            } else {
                                Text("<\(part.body.count) bytes of binary data>")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(nsColor: .controlBackgroundColor))
                        .clipShape(.rect(cornerRadius: 6))
                    }
                }
                .padding(8)
            }
        }
    }

    private func parseParts() -> [MultipartPart] {
        guard let contentType, let boundary = MultipartParser.boundary(from: contentType) else { return [] }
        return MultipartParser.parse(data: data, boundary: boundary)
    }
}
