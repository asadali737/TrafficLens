//
//  BodyViewerToolbar.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit

struct BodyViewerToolbar: View {
    @Binding var mode: BodyMode
    @Binding var searchText: String
    @Binding var searchToken: Int
    let availableModes: [BodyMode]
    let decoded: Data
    let format: BodyFormat
    let textDisplayLimit: Int

    @State private var exportError: String?

    var body: some View {
        HStack(spacing: 8) {
            Picker("Format", selection: $mode) {
                ForEach(availableModes) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 200)

            if mode != .image && mode != .tree {
                HStack(spacing: 4) {
                    TextField("Search", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 140)
                    Button("Find Next", systemImage: "chevron.down") {
                        searchToken += 1
                    }
                    .labelStyle(.iconOnly)
                    .help("Find next")
                }
            }

            Spacer()

            Button {
                copy()
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
            .help("Copy body")

            Button {
                export()
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .help("Export body")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .alert("Export Failed", isPresented: exportErrorBinding) {
            Button("OK", role: .cancel) { exportError = nil }
        } message: {
            Text(exportError ?? "")
        }
    }

    private var exportErrorBinding: Binding<Bool> {
        Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })
    }

    private func copy() {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if format == .image, let image = NSImage(data: decoded) {
            pasteboard.writeObjects([image])
            return
        }
        let text: String
        switch mode {
        case .hex:
            text = HexDump.string(from: decoded)
        case .tree:
            text = JSONPrettyPrinter.pretty(decoded) ?? BodyText.display(decoded)
        case .image:
            text = BodyText.display(decoded)
        case .pretty:
            text = format.prettyText(decoded, limit: textDisplayLimit)
        }
        pasteboard.setString(text, forType: .string)
    }

    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "body.\(fileExtension)"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try decoded.write(to: url)
        } catch {
            exportError = error.localizedDescription
        }
    }

    private var fileExtension: String {
        switch format {
        case .json: "json"
        case .xml: "xml"
        case .html: "html"
        case .image: "png"
        case .text, .form, .multipart: "txt"
        case .binary: "bin"
        }
    }
}
