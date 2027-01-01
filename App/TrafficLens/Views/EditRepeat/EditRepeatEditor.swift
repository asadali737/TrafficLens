//
//  EditRepeatEditor.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import Observation
import AppKit
import FlowStore
import RequestSender

/// Editable state of a request in the Edit and Repeat window, including the
/// structured fields, the raw text, and the result of sending it.
@MainActor
@Observable
final class EditRepeatEditor {
    /// HTTP method of the request.
    var method = "GET"
    /// Full request URL.
    var url = ""
    /// Query parameters parsed from the URL.
    var queryItems: [EditableQueryItem] = []
    /// Request headers with their enabled state.
    var headers: [EditableHeader] = []
    /// How the request body is represented.
    var bodyMode: RequestBodyMode = .none
    /// Text of the request body for the text-based body modes.
    var bodyText = ""
    /// Whether `bodyText` was changed by the user since the flow was loaded.
    var bodyEdited = false
    /// Bytes of the binary body, when the body mode is binary.
    var binaryData: Data?
    /// Display name of the selected binary body file.
    var binaryFileName: String?
    /// Text of the whole request in raw editing mode.
    var rawText = ""
    /// Whether `rawText` was changed by the user since it was generated.
    var rawEdited = false
    /// Validation failure from the last edit or send attempt.
    var validationError: RequestValidationError?
    /// Flow produced by the last successful send.
    var responseFlow: Flow?
    /// Whether a request is currently being sent.
    var isSending = false
    /// Identifier of the flow this request was loaded from.
    var originalFlowID: Int?
    /// Whether headers are edited as bulk text instead of rows.
    var bulkHeaders = false
    /// Text of the headers while bulk editing is active.
    var bulkHeadersText = ""

    /// Body of the flow as loaded, used when the body was not edited.
    private var originalBody: Data?
    /// URL last written by `queryChanged()`, used to ignore the resulting change.
    private var lastURLFromQuery: String?
    /// Whether a flow has already been loaded into the editor.
    private var loaded = false

    /// Loads a captured flow into the editor once.
    /// - Parameter flow: The flow to edit.
    func load(flow: Flow) {
        guard !loaded else { return }
        loaded = true
        let draft = RequestDraft.from(flow: flow)
        apply(draft)
    }

    /// Copies a draft into the editor's fields and resets the edit flags.
    /// - Parameter draft: The draft to display.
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

    /// Re-parses the query items after the URL text was edited.
    func urlChanged() {
        guard loaded else { return }
        if url == lastURLFromQuery { return }
        queryItems = Self.parseQuery(from: url)
    }

    /// Rebuilds the URL from the query item rows.
    func queryChanged() {
        guard loaded else { return }
        let base = Self.baseURL(from: url)
        let newURL = Self.buildURL(base: base, items: queryItems)
        lastURLFromQuery = newURL
        url = newURL
    }

    /// Extracts the query parameters of a URL as editable rows.
    /// - Parameter url: URL text to parse.
    /// - Returns: One row per query item, or an empty array when the URL has none.
    static func parseQuery(from url: String) -> [EditableQueryItem] {
        guard let components = URLComponents(string: url), let items = components.queryItems else { return [] }
        return items.map { EditableQueryItem(name: $0.name, value: $0.value ?? "") }
    }

    /// Returns the URL without its query string.
    /// - Parameter url: URL text to strip.
    /// - Returns: The URL without query items, or the input when it cannot be parsed.
    static func baseURL(from url: String) -> String {
        guard var components = URLComponents(string: url) else { return url }
        components.queryItems = nil
        return components.string ?? url
    }

    /// Appends the named query items to a base URL.
    /// - Parameters:
    ///   - base: URL without a query string.
    ///   - items: Query rows to append; rows with an empty name are skipped.
    /// - Returns: The combined URL, or the base when it cannot be parsed.
    static func buildURL(base: String, items: [EditableQueryItem]) -> String {
        guard var components = URLComponents(string: base) else { return base }
        let nonEmpty = items.filter { !$0.name.isEmpty }
        components.queryItems = nonEmpty.isEmpty ? nil : nonEmpty.map { URLQueryItem(name: $0.name, value: $0.value) }
        return components.string ?? base
    }

    // MARK: - Headers

    /// Switches between the header row table and bulk text editing, converting
    /// the current content in the direction of the switch.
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

    /// Adjusts the body state after the body mode picker changed.
    /// - Parameter oldMode: The body mode that was active before the change.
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

    /// Presents an open panel and loads the chosen file as the binary body.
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

    /// Pretty-prints the body text as JSON, or records a validation error when
    /// the text is not valid JSON.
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

    /// Regenerates the raw request text from the current structured fields.
    func switchToRaw() {
        rawText = RequestValidator.rawString(for: currentDraft())
        rawEdited = false
    }

    /// Parses the raw request text back into the structured fields when it was edited.
    /// - Returns: `true` when the fields are up to date, `false` when parsing failed.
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

    /// Builds a request draft from the current structured fields.
    /// - Returns: The draft that would be sent.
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

    /// Validates the request and sends it, storing the resulting flow.
    /// - Parameter model: App model that performs the send.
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
