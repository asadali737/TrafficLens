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

@MainActor
@Observable
final class EditRepeatEditor {
    var method = "GET"
    var url = ""
    var queryItems: [EditableQueryItem] = []
    var headers: [EditableHeader] = []
    var bodyMode: RequestBodyMode = .none
    var bodyText = ""
    var bodyEdited = false
    var binaryData: Data?
    var binaryFileName: String?
    var rawText = ""
    var rawEdited = false
    var validationError: RequestValidationError?
    var responseFlow: Flow?
    var isSending = false
    var originalFlowID: Int?
    var bulkHeaders = false
    var bulkHeadersText = ""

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
