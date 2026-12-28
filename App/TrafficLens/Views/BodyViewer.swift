import SwiftUI
import AppKit
import FlowStore
import ProxyCore

enum BodyFormat: Equatable {
    case json
    case xml
    case html
    case form
    case multipart
    case image
    case text
    case binary

    static func detect(contentType: String?, data: Data) -> BodyFormat {
        let type = (contentType ?? "").lowercased()
        if type.contains("json") { return .json }
        if type.contains("xml") { return .xml }
        if type.contains("html") { return .html }
        if type.contains("x-www-form-urlencoded") { return .form }
        if type.contains("multipart/form-data") { return .multipart }
        if type.hasPrefix("image/") { return .image }
        if type.hasPrefix("text/") || type.contains("javascript") || type.contains("css") || type.contains("graphql") {
            return .text
        }
        if data.isEmpty { return .text }
        if data.contains(0) { return .binary }
        if String(data: data, encoding: .utf8) != nil { return .text }
        return .binary
    }
}

enum BodyMode: String, CaseIterable, Identifiable {
    case pretty
    case tree
    case hex
    case image

    var id: String { rawValue }

    var title: String {
        switch self {
        case .pretty: return "Pretty"
        case .tree: return "Tree"
        case .hex: return "Hex"
        case .image: return "Image"
        }
    }
}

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
                toolbar(format: format, decoded: decoded, availableModes: availableModes)
                Divider()
                content(format: format, decoded: decoded, mode: mode)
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

    private func toolbar(format: BodyFormat, decoded: Data, availableModes: [BodyMode]) -> some View {
        HStack(spacing: 8) {
            Picker("", selection: $mode) {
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
                    Button {
                        searchToken += 1
                    } label: {
                        Image(systemName: "chevron.down")
                    }
                    .help("Find next")
                }
            }

            Spacer()

            Button {
                copy(decoded: decoded, format: format)
            } label: {
                Label("Copy", systemImage: "doc.on.doc")
            }
            .help("Copy body")

            Button {
                export(decoded: decoded, format: format)
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .help("Export body")
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    @ViewBuilder
    private func content(format: BodyFormat, decoded: Data, mode: BodyMode) -> some View {
        switch mode {
        case .image:
            imageView(decoded)
        case .tree:
            JSONTreeView(data: decoded)
        case .hex:
            TextViewRepresentable(
                text: HexDump.string(from: decoded, limit: hexDisplayLimit),
                searchText: searchText,
                searchToken: searchToken
            )
        case .pretty:
            switch format {
            case .json:
                TextViewRepresentable(
                    text: prettyJSON(decoded),
                    searchText: searchText,
                    searchToken: searchToken
                )
            case .xml:
                TextViewRepresentable(
                    text: prettyXML(decoded),
                    searchText: searchText,
                    searchToken: searchToken
                )
            case .html:
                TextViewRepresentable(
                    text: displayText(decoded),
                    searchText: searchText,
                    searchToken: searchToken
                )
            case .form:
                FormDataView(data: decoded)
            case .multipart:
                MultipartView(data: decoded, contentType: contentType)
            case .image:
                imageView(decoded)
            case .text:
                TextViewRepresentable(
                    text: displayText(decoded),
                    searchText: searchText,
                    searchToken: searchToken
                )
            case .binary:
                TextViewRepresentable(
                    text: HexDump.string(from: decoded, limit: hexDisplayLimit),
                    searchText: searchText,
                    searchToken: searchToken
                )
            }
        }
    }

    @ViewBuilder
    private func imageView(_ data: Data) -> some View {
        if let image = NSImage(data: data) {
            ScrollView([.horizontal, .vertical]) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 600, maxHeight: 600)
                    .padding()
            }
        } else {
            ContentUnavailableView("Not an Image", systemImage: "photo")
        }
    }

    private func displayText(_ data: Data) -> String {
        if data.count > textDisplayLimit {
            let prefix = data.prefix(textDisplayLimit)
            return String(decoding: prefix, as: UTF8.self) + "\n\n… truncated: showing first \(Formatters.bytes(textDisplayLimit)) of \(Formatters.bytes(data.count))"
        }
        return String(decoding: data, as: UTF8.self)
    }

    private func prettyJSON(_ data: Data) -> String {
        if data.count > textDisplayLimit {
            return displayText(data)
        }
        return JSONPrettyPrinter.pretty(data) ?? displayText(data)
    }

    private func prettyXML(_ data: Data) -> String {
        if data.count > textDisplayLimit {
            return displayText(data)
        }
        return XMLPrettyPrinter.pretty(data) ?? displayText(data)
    }

    private func copy(decoded: Data, format: BodyFormat) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if format == .image, let image = NSImage(data: decoded) {
            pasteboard.writeObjects([image])
            return
        }
        let text: String
        switch mode {
        case .hex:
            text = HexDump.string(from: decoded, limit: hexDisplayLimit)
        case .tree:
            text = prettyJSON(decoded)
        case .image:
            text = displayText(decoded)
        case .pretty:
            switch format {
            case .json: text = prettyJSON(decoded)
            case .xml: text = prettyXML(decoded)
            default: text = displayText(decoded)
            }
        }
        pasteboard.setString(text, forType: .string)
    }

    private func export(decoded: Data, format: BodyFormat) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "body.\(fileExtension(for: format))"
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            try? decoded.write(to: url)
        }
    }

    private func fileExtension(for format: BodyFormat) -> String {
        switch format {
        case .json: return "json"
        case .xml: return "xml"
        case .html: return "html"
        case .image: return "png"
        case .text, .form, .multipart: return "txt"
        case .binary: return "bin"
        }
    }
}

// MARK: - Pretty printers

enum JSONPrettyPrinter {
    static func pretty(_ data: Data) -> String? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        guard let pretty = try? JSONSerialization.data(
            withJSONObject: object,
            options: [.prettyPrinted, .fragmentsAllowed, .withoutEscapingSlashes]
        ) else {
            return nil
        }
        return String(data: pretty, encoding: .utf8)
    }
}

enum XMLPrettyPrinter {
    static func pretty(_ data: Data) -> String? {
        guard let document = try? XMLDocument(data: data, options: []) else { return nil }
        let formatted = document.xmlData(options: .nodePrettyPrint)
        return String(data: formatted, encoding: .utf8)
    }
}

enum HexDump {
    static func string(from data: Data, limit: Int = 64 * 1024) -> String {
        let bytes = [UInt8](data.prefix(limit))
        var lines: [String] = []
        var offset = 0
        while offset < bytes.count {
            let end = min(offset + 16, bytes.count)
            let chunk = bytes[offset..<end]
            let hex = chunk.map { String(format: "%02x", $0) }.joined(separator: " ")
            let paddedHex = hex.padding(toLength: 16 * 3 - 1, withPad: " ", startingAt: 0)
            let ascii = chunk.map { byte -> String in
                if byte >= 32 && byte < 127 {
                    return String(UnicodeScalar(byte))
                }
                return "."
            }.joined()
            lines.append(String(format: "%08x  %@  %@", offset, paddedHex, ascii))
            offset += 16
        }
        if data.count > limit {
            lines.append("")
            lines.append("… truncated: showing first \(Formatters.bytes(limit)) of \(Formatters.bytes(data.count))")
        }
        return lines.joined(separator: "\n")
    }
}

// MARK: - JSON tree

struct JSONNode: Identifiable {
    let id = UUID()
    let key: String?
    let value: String?
    let children: [JSONNode]?

    static func parse(_ data: Data) -> [JSONNode]? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            return nil
        }
        return [node(from: object, key: nil)]
    }

    private static func node(from object: Any, key: String?) -> JSONNode {
        if let dictionary = object as? [String: Any] {
            let children = dictionary.keys.sorted().map { node(from: dictionary[$0]!, key: $0) }
            return JSONNode(key: key, value: nil, children: children)
        }
        if let array = object as? [Any] {
            let children = array.enumerated().map { node(from: $1, key: "[\($0)]") }
            return JSONNode(key: key, value: nil, children: children)
        }
        if let string = object as? String {
            return JSONNode(key: key, value: "\"\(string)\"", children: nil)
        }
        if let number = object as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return JSONNode(key: key, value: number.boolValue ? "true" : "false", children: nil)
            }
            return JSONNode(key: key, value: number.stringValue, children: nil)
        }
        if object is NSNull {
            return JSONNode(key: key, value: "null", children: nil)
        }
        return JSONNode(key: key, value: "\(object)", children: nil)
    }
}

struct JSONTreeView: View {
    let data: Data

    var body: some View {
        if let nodes = JSONNode.parse(data) {
            List {
                OutlineGroup(nodes, children: \.children) { node in
                    HStack(spacing: 6) {
                        if let key = node.key {
                            Text(key).foregroundStyle(.secondary)
                        }
                        if let value = node.value {
                            Text(value).font(.system(.caption, design: .monospaced))
                        }
                    }
                }
            }
            .listStyle(.plain)
        } else {
            ContentUnavailableView("Invalid JSON", systemImage: "exclamationmark.triangle")
        }
    }
}

// MARK: - Form data

struct FormDataView: View {
    let data: Data

    var body: some View {
        let items = parseForm(data)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 8) {
                        Text(item.name)
                            .font(.system(.caption, design: .monospaced))
                            .foregroundStyle(.secondary)
                            .frame(width: 140, alignment: .leading)
                        Text(item.value)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                        Spacer(minLength: 0)
                    }
                }
            }
            .padding(8)
        }
    }

    private func parseForm(_ data: Data) -> [QueryItem] {
        let text = String(decoding: data, as: UTF8.self)
        return text.split(separator: "&").map { pair in
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            let rawName = String(parts.first ?? "")
            let rawValue = parts.count > 1 ? String(parts[1]) : ""
            let name = rawName.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? rawName
            let value = rawValue.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? rawValue
            return QueryItem(name: name, value: value)
        }
    }
}

// MARK: - Multipart

struct MultipartPart: Identifiable {
    let id = UUID()
    let headers: [HeaderField]
    let body: Data
}

enum MultipartParser {
    static func boundary(from contentType: String) -> String? {
        for component in contentType.split(separator: ";") {
            let trimmed = component.trimmingCharacters(in: .whitespaces)
            if trimmed.lowercased().hasPrefix("boundary=") {
                var value = String(trimmed.dropFirst("boundary=".count))
                if value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2 {
                    value = String(value.dropFirst().dropLast())
                }
                return value
            }
        }
        return nil
    }

    static func parse(data: Data, boundary: String) -> [MultipartPart] {
        let delimiter = Data("--\(boundary)".utf8)
        let crlf = Data("\r\n".utf8)
        let headerSeparator = Data("\r\n\r\n".utf8)
        var parts: [MultipartPart] = []
        var searchStart = data.startIndex

        while let range = data.range(of: delimiter, options: [], in: searchStart..<data.endIndex) {
            let afterDelimiter = range.upperBound
            if data[afterDelimiter...].starts(with: Data("--".utf8)) {
                break
            }
            var partStart = afterDelimiter
            if data[partStart...].starts(with: crlf) {
                partStart = data.index(partStart, offsetBy: 2)
            }
            guard let nextRange = data.range(of: delimiter, options: [], in: partStart..<data.endIndex) else {
                break
            }
            var partEnd = nextRange.lowerBound
            if partEnd >= data.index(partStart, offsetBy: 2) {
                let before = data.index(partEnd, offsetBy: -2)
                if data[before..<partEnd] == crlf {
                    partEnd = before
                }
            }
            let partData = data[partStart..<partEnd]
            if let headerEnd = partData.range(of: headerSeparator) {
                let headerText = String(decoding: partData[partData.startIndex..<headerEnd.lowerBound], as: UTF8.self)
                let headers = headerText.split(separator: "\r\n").compactMap { line -> HeaderField? in
                    guard let colon = line.firstIndex(of: ":") else { return nil }
                    let name = String(line.prefix(upTo: colon)).trimmingCharacters(in: .whitespaces)
                    let value = String(line.dropFirst(line.distance(from: line.startIndex, to: colon) + 1))
                        .trimmingCharacters(in: .whitespaces)
                    return HeaderField(name: name, value: value)
                }
                let body = Data(partData[headerEnd.upperBound...])
                parts.append(MultipartPart(headers: headers, body: body))
            }
            searchStart = nextRange.lowerBound
        }
        return parts
    }
}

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
                        .clipShape(RoundedRectangle(cornerRadius: 6))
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
