import SwiftUI
import AppKit
import FlowStore
import RequestSender

struct EditableHeader: Identifiable, Equatable {
    let id = UUID()
    var enabled: Bool
    var name: String
    var value: String
}

struct EditableQueryItem: Identifiable, Equatable {
    let id = UUID()
    var name: String
    var value: String
}

enum EditorTab: String, CaseIterable, Identifiable {
    case params
    case raw

    var id: String { rawValue }
}

@MainActor
final class EditRepeatEditor: ObservableObject {
    @Published var method = "GET"
    @Published var url = ""
    @Published var queryItems: [EditableQueryItem] = []
    @Published var headers: [EditableHeader] = []
    @Published var bodyMode: RequestBodyMode = .none
    @Published var bodyText = ""
    @Published var bodyEdited = false
    @Published var binaryData: Data?
    @Published var binaryFileName: String?
    @Published var rawText = ""
    @Published var rawEdited = false
    @Published var validationError: RequestValidationError?
    @Published var responseFlow: Flow?
    @Published var isSending = false
    @Published var originalFlowID: Int?
    @Published var bulkHeaders = false
    @Published var bulkHeadersText = ""

    private var originalBody: Data?
    private var lastURLFromQuery: String?
    private var loaded = false

    func load(flow: Flow) {
        guard !loaded else { return }
        loaded = true
        let draft = RequestDraft.from(flow: flow)
        apply(draft)
    }

    private func apply(_ draft: RequestDraft) {
        method = draft.method
        url = draft.url
        queryItems = Self.parseQuery(from: draft.url)
        headers = draft.headers.map { EditableHeader(enabled: true, name: $0.name, value: $0.value) }
        bodyMode = draft.bodyMode
        originalFlowID = draft.originalFlowID
        originalBody = draft.body
        bodyEdited = false
        binaryData = nil
        binaryFileName = nil
        if let body = draft.body {
            if draft.bodyMode == .binary {
                binaryData = body
                binaryFileName = "Original body (\(Formatters.bytes(body.count)))"
                bodyText = ""
            } else {
                bodyText = String(decoding: body, as: UTF8.self)
            }
        } else {
            bodyText = ""
        }
        rawText = RequestValidator.rawString(for: draft)
        rawEdited = false
        validationError = nil
    }

    // MARK: - URL and query

    func urlChanged() {
        guard loaded else { return }
        if url == lastURLFromQuery { return }
        queryItems = Self.parseQuery(from: url)
    }

    func queryChanged() {
        guard loaded else { return }
        let base = Self.baseURL(from: url)
        let newURL = Self.buildURL(base: base, items: queryItems)
        lastURLFromQuery = newURL
        url = newURL
    }

    static func parseQuery(from url: String) -> [EditableQueryItem] {
        guard let components = URLComponents(string: url), let items = components.queryItems else { return [] }
        return items.map { EditableQueryItem(name: $0.name, value: $0.value ?? "") }
    }

    static func baseURL(from url: String) -> String {
        guard var components = URLComponents(string: url) else { return url }
        components.queryItems = nil
        return components.string ?? url
    }

    static func buildURL(base: String, items: [EditableQueryItem]) -> String {
        guard var components = URLComponents(string: base) else { return base }
        let nonEmpty = items.filter { !$0.name.isEmpty }
        components.queryItems = nonEmpty.isEmpty ? nil : nonEmpty.map { URLQueryItem(name: $0.name, value: $0.value) }
        return components.string ?? base
    }

    // MARK: - Headers

    func toggleBulkHeaders() {
        if bulkHeaders {
            // Leaving bulk edit: parse the text back into rows.
            headers = bulkHeadersText
                .split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.hasPrefix("#") }
                .map { line in
                    if let colon = line.firstIndex(of: ":") {
                        let name = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
                        let value = String(line.dropFirst(line.distance(from: line.startIndex, to: colon) + 1))
                            .trimmingCharacters(in: .whitespaces)
                        return EditableHeader(enabled: true, name: name, value: value)
                    }
                    return EditableHeader(enabled: true, name: line, value: "")
                }
            bulkHeaders = false
        } else {
            bulkHeadersText = headers
                .filter(\.enabled)
                .map { "\($0.name): \($0.value)" }
                .joined(separator: "\n")
            bulkHeaders = true
        }
    }

    // MARK: - Body

    func bodyModeChanged(from oldMode: RequestBodyMode) {
        guard loaded else { return }
        if bodyMode == .none {
            bodyEdited = false
        } else if bodyMode == .binary {
            if binaryData == nil {
                binaryData = originalBody
                binaryFileName = originalBody.map { "Original body (\(Formatters.bytes($0.count)))" }
            }
        } else if oldMode == .none || oldMode == .binary {
            bodyEdited = true
        }
    }

    func chooseBinaryFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url, let data = try? Data(contentsOf: url) else { return }
        binaryData = data
        binaryFileName = url.lastPathComponent
        bodyMode = .binary
        bodyEdited = true
    }

    func formatJSON() {
        guard let data = bodyText.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
              let pretty = try? JSONSerialization.data(
                withJSONObject: object,
                options: [.prettyPrinted, .fragmentsAllowed, .withoutEscapingSlashes]
              ),
              let text = String(data: pretty, encoding: .utf8) else {
            validationError = RequestValidationError(field: .raw, message: "The body is not valid JSON.")
            return
        }
        bodyText = text
        bodyEdited = true
        validationError = nil
    }

    // MARK: - Raw

    func switchToRaw() {
        rawText = RequestValidator.rawString(for: currentDraft())
        rawEdited = false
    }

    func applyRawIfNeeded() -> Bool {
        guard rawEdited else { return true }
        do {
            let draft = try RequestValidator.parseRaw(rawText, originalFlowID: originalFlowID)
            apply(draft)
            return true
        } catch let error as RequestValidationError {
            validationError = error
            return false
        } catch {
            validationError = RequestValidationError(field: .raw, message: error.localizedDescription)
            return false
        }
    }

    // MARK: - Draft and send

    func currentDraft() -> RequestDraft {
        let enabledHeaders = headers.filter(\.enabled).map { HeaderField(name: $0.name, value: $0.value) }
        let body: Data?
        switch bodyMode {
        case .none:
            body = nil
        case .binary:
            body = binaryData
        case .json, .form, .multipart, .raw:
            if bodyEdited {
                body = Data(bodyText.utf8)
            } else {
                body = originalBody
            }
        }
        return RequestDraft(
            method: method,
            url: url,
            headers: enabledHeaders,
            body: body,
            bodyMode: bodyMode,
            originalFlowID: originalFlowID
        )
    }

    func send(model: AppModel) async {
        validationError = nil
        let draft: RequestDraft
        if rawEdited {
            do {
                draft = try RequestValidator.parseRaw(rawText, originalFlowID: originalFlowID)
            } catch let error as RequestValidationError {
                validationError = error
                return
            } catch {
                validationError = RequestValidationError(field: .raw, message: error.localizedDescription)
                return
            }
        } else {
            draft = currentDraft()
        }
        do {
            try RequestValidator.validate(draft)
        } catch let error as RequestValidationError {
            validationError = error
            return
        } catch {
            validationError = RequestValidationError(field: .url, message: error.localizedDescription)
            return
        }
        isSending = true
        defer { isSending = false }
        responseFlow = await model.sendDraft(draft)
    }
}

struct EditRepeatWindow: View {
    let flowID: Int?
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @StateObject private var editor = EditRepeatEditor()
    @State private var tab: EditorTab = .params
    @State private var responseTab: ResponseTab = .header

    var body: some View {
        HSplitView {
            requestEditor
                .frame(minWidth: 440, maxHeight: .infinity)
            responsePane
                .frame(minWidth: 360, maxHeight: .infinity)
        }
        .frame(minWidth: 920, minHeight: 620)
        .onAppear {
            if let flowID, let flow = model.flow(id: flowID) {
                editor.load(flow: flow)
            }
        }
    }

    // MARK: - Request editor

    private var requestEditor: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Picker("", selection: $editor.method) {
                    ForEach(["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"], id: \.self) { method in
                        Text(method).tag(method)
                    }
                }
                .labelsHidden()
                .frame(width: 100)
                TextField("https://example.com/path", text: $editor.url)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(.body, design: .monospaced))
                    .onChange(of: editor.url) { _, _ in
                        editor.urlChanged()
                    }
            }
            .padding(12)
            Divider()
            Picker("", selection: $tab) {
                Text("Params").tag(EditorTab.params)
                Text("Raw").tag(EditorTab.raw)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(12)
            .onChange(of: tab) { _, newTab in
                if newTab == .raw {
                    editor.switchToRaw()
                } else {
                    _ = editor.applyRawIfNeeded()
                }
            }
            Divider()
            if tab == .params {
                paramsEditor
            } else {
                TextEditor(text: $editor.rawText)
                    .font(.system(.body, design: .monospaced))
                    .padding(6)
                    .onChange(of: editor.rawText) { _, _ in
                        editor.rawEdited = true
                    }
            }
            Divider()
            footer
        }
    }

    private var paramsEditor: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                querySection
                headersSection
                bodySection
            }
            .padding(12)
        }
    }

    private var querySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Query")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Add") {
                    editor.queryItems.append(EditableQueryItem(name: "", value: ""))
                    editor.queryChanged()
                }
                .buttonStyle(.borderless)
            }
            ForEach($editor.queryItems) { $item in
                HStack(spacing: 6) {
                    TextField("Name", text: $item.name)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: item.name) { _, _ in editor.queryChanged() }
                    TextField("Value", text: $item.value)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: item.value) { _, _ in editor.queryChanged() }
                    Button {
                        editor.queryItems.removeAll { $0.id == item.id }
                        editor.queryChanged()
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.borderless)
                }
            }
        }
    }

    private var headersSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Headers")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button(editor.bulkHeaders ? "Table" : "Bulk Edit") {
                    editor.toggleBulkHeaders()
                }
                .buttonStyle(.borderless)
                if !editor.bulkHeaders {
                    Button("Add") {
                        editor.headers.append(EditableHeader(enabled: true, name: "", value: ""))
                    }
                    .buttonStyle(.borderless)
                }
            }
            if editor.bulkHeaders {
                TextEditor(text: $editor.bulkHeadersText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(minHeight: 120)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Color.secondary.opacity(0.3))
                    )
            } else {
                ForEach($editor.headers) { $header in
                    HStack(spacing: 6) {
                        Toggle("", isOn: $header.enabled)
                            .labelsHidden()
                        TextField("Name", text: $header.name)
                            .textFieldStyle(.roundedBorder)
                        TextField("Value", text: $header.value)
                            .textFieldStyle(.roundedBorder)
                        Button {
                            editor.headers.removeAll { $0.id == header.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                    }
                }
            }
        }
    }

    private var bodySection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Body")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Picker("", selection: $editor.bodyMode) {
                    ForEach(RequestBodyMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .labelsHidden()
                .frame(width: 130)
                .onChange(of: editor.bodyMode) { oldMode, newMode in
                    editor.bodyModeChanged(from: oldMode)
                }
            }
            switch editor.bodyMode {
            case .none:
                Text("No body")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            case .binary:
                HStack {
                    Text(editor.binaryFileName ?? "No file selected")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Choose File…") {
                        editor.chooseBinaryFile()
                    }
                }
            case .json, .form, .multipart, .raw:
                if editor.bodyMode == .json {
                    HStack {
                        Spacer()
                        Button("Format JSON") {
                            editor.formatJSON()
                        }
                        .buttonStyle(.borderless)
                    }
                }
                TextEditor(text: $editor.bodyText)
                    .font(.system(.body, design: .monospaced))
                    .frame(minHeight: 140)
                    .overlay(
                        RoundedRectangle(cornerRadius: 4)
                            .stroke(Color.secondary.opacity(0.3))
                    )
                    .onChange(of: editor.bodyText) { _, _ in
                        editor.bodyEdited = true
                    }
            }
        }
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let error = editor.validationError {
                Text("\(error.field.rawValue.capitalized): \(error.message)")
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
            HStack {
                Button("Cancel") {
                    dismiss()
                }
                Spacer()
                Button {
                    Task { await editor.send(model: model) }
                } label: {
                    if editor.isSending {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Send", systemImage: "paperplane")
                    }
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(editor.isSending)
            }
        }
        .padding(12)
    }

    // MARK: - Response pane

    private var responsePane: some View {
        VStack(alignment: .leading, spacing: 0) {
            if editor.isSending {
                ProgressView("Sending…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let flow = editor.responseFlow {
                responseContent(flow)
            } else {
                ContentUnavailableView(
                    "No Response Yet",
                    systemImage: "paperplane",
                    description: Text("Send the request to see the response here.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private func responseContent(_ flow: Flow) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                if let response = flow.response {
                    Text("\(response.status) \(response.reason)")
                        .font(.headline)
                        .foregroundStyle(response.status >= 400 ? .red : .primary)
                } else {
                    Text(Formatters.stateTitle(flow.state))
                        .font(.headline)
                        .foregroundStyle(flow.state == .failed ? .red : .secondary)
                }
                if let duration = flow.timing.duration {
                    Text(Formatters.duration(duration))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(Formatters.bytes(flow.bytesReceived))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if flow.isResent {
                    Text("Resent")
                        .font(.caption)
                        .foregroundStyle(.purple)
                }
                Spacer()
            }
            .padding(12)
            if let response = flow.response, response.status == 401 || response.status == 403 {
                Text("A captured token or cookie may have expired.")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
            if let error = flow.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }
            if let response = flow.response {
                Divider()
                Picker("", selection: $responseTab) {
                    Text("Header").tag(ResponseTab.header)
                    Text("Body").tag(ResponseTab.body)
                    Text("Raw").tag(ResponseTab.raw)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(8)
                Divider()
                switch responseTab {
                case .header, .setCookie:
                    HeaderListView(headers: response.headers)
                case .body:
                    BodyViewer(
                        storage: response.body,
                        contentType: response.header("Content-Type"),
                        contentEncoding: response.header("Content-Encoding")
                    )
                case .raw:
                    TextViewRepresentable(text: RawMessage.response(flow))
                }
            }
        }
    }
}
