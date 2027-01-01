//
//  BodyViewerToolbar.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import AppKit

/// Toolbar above the body viewer with the mode picker, search field, copy and
/// export actions.
struct BodyViewerToolbar: View {
    /// Selected presentation mode.
    @Binding var mode: BodyMode
    /// Text the user is searching for.
    @Binding var searchText: String
    /// Counter incremented to advance to the next search match.
    @Binding var searchToken: Int
    /// Modes offered in the picker.
    let availableModes: [BodyMode]
    /// Decoded body bytes used for copying and exporting.
    let decoded: Data
    /// Detected format of the body.
    let format: BodyFormat
    /// Maximum number of bytes rendered in text modes.
    let textDisplayLimit: Int

    /// Message shown in the export failure alert, or `nil` when no alert is shown.
    @State private var exportError: String?

    /// The view's content.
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

    /// Binding that presents the export failure alert while `exportError` is set.
    private var exportErrorBinding: Binding<Bool> {
        Binding(get: { exportError != nil }, set: { if !$0 { exportError = nil } })
    }

    /// Copies the body to the pasteboard, as an image when the format is an
    /// image and as text otherwise.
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

    /// Prompts for a destination and writes the decoded body bytes to disk.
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

    /// File extension suggested for the exported body.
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
