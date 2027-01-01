//
//  RulesEditorModel.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import AppKit
import Observation
import RuleEngine

/// Owns the Map Local rule draft and the editing logic behind `RulesWindow`.
@MainActor
@Observable
final class RulesEditorModel {
    /// Identifier of the rule selected in the list.
    var selectedID: UUID?
    /// Working copy of the selected rule being edited.
    var draft: MapLocalRule?
    /// Raw HTTP message text shown in the response editor.
    var rawMessage = ""
    /// Error produced while parsing `rawMessage`, if any.
    var rawError: String?
    /// Warning about the JSON body of the draft, if any.
    var jsonWarning: String?
    /// Warning shown when the draft pattern duplicates another rule.
    var duplicateWarning: String?

    /// HTTP method choices offered by the method picker.
    static let methods = ["Any", "GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"]

    /// Cached description of the selected local file, refreshed when the path changes.
    private(set) var fileInfoText: String?

    /// Shared app model that owns the rule store.
    private let model: AppModel
    /// Whether the initial selection has already been loaded.
    private var loaded = false
    /// Pending debounced save task.
    private var saveTask: Task<Void, Never>?

    /// Creates an editor model backed by the given app model.
    /// - Parameter model: Shared app model that owns the rule store.
    init(model: AppModel) {
        self.model = model
    }

    // MARK: - Draft projections

    /// Name of the draft rule, committing edits after a short delay.
    var draftName: String {
        get { draft?.name ?? "" }
        set { draft?.name = newValue; scheduleCommit() }
    }

    /// URL pattern of the draft rule, committing edits after a short delay.
    var draftPattern: String {
        get { draft?.pattern ?? "" }
        set { draft?.pattern = newValue; scheduleCommit() }
    }

    /// Pattern matching kind of the draft rule, committing edits after a short delay.
    var draftPatternKind: MapLocalPatternKind {
        get { draft?.patternKind ?? .wildcard }
        set { draft?.patternKind = newValue; scheduleCommit() }
    }

    /// Whether the draft rule matches the query string, committing edits after a short delay.
    var draftIncludeQuery: Bool {
        get { draft?.includeQuery ?? true }
        set { draft?.includeQuery = newValue; scheduleCommit() }
    }

    /// HTTP method filter of the draft rule, committing edits after a short delay.
    var draftMethod: String {
        get { draft?.method ?? "Any" }
        set { draft?.method = newValue; scheduleCommit() }
    }

    /// Artificial delay in milliseconds applied by the draft rule.
    var draftDelayMilliseconds: Int {
        get { draft?.delayMilliseconds ?? 0 }
        set { draft?.delayMilliseconds = max(0, newValue); scheduleCommit() }
    }

    /// Response source of the draft rule.
    var draftSource: MapLocalSource {
        get { draft?.source ?? .message }
        set { setSource(newValue) }
    }

    // MARK: - Selection

    /// Selects the requested rule, or the first rule, the first time the window opens.
    func loadInitialSelection() {
        guard !loaded else { return }
        loaded = true
        if let requested = model.mapLocalSelectedRuleID,
           let rule = model.mapLocalRules.first(where: { $0.id == requested }) {
            select(rule)
        } else if let first = model.mapLocalRules.first {
            select(first)
        }
    }

    /// Selects the given rule and loads it into the draft.
    /// - Parameter rule: Rule to select.
    func select(_ rule: MapLocalRule) {
        flushPendingCommit()
        selectedID = rule.id
        loadDraft(rule)
    }

    /// Reacts to a list selection change by loading the newly selected rule.
    /// - Parameter newValue: Identifier of the newly selected rule, or `nil` when cleared.
    func selectionChanged(to newValue: UUID?) {
        guard let newValue, let rule = model.mapLocalRules.first(where: { $0.id == newValue }) else {
            if newValue == nil {
                draft = nil
                rawMessage = ""
                rawError = nil
                jsonWarning = nil
            }
            return
        }
        if draft?.id != newValue {
            flushPendingCommit()
            loadDraft(rule)
        }
    }

    // MARK: - Draft

    /// Loads a rule into the draft and refreshes the raw message and warnings.
    /// - Parameter rule: Rule to load.
    func loadDraft(_ rule: MapLocalRule) {
        draft = rule
        rawMessage = MapLocalMessageCodec.encode(
            status: rule.status,
            reason: "",
            headers: rule.headers,
            body: rule.body
        )
        rawError = nil
        duplicateWarning = nil
        updateJSONWarning()
        refreshFileInfo()
    }

    /// Writes the draft back to the store unless its pattern duplicates another rule.
    func commitDraft() {
        guard let draft else { return }
        if model.ruleStore.isDuplicatePattern(draft.pattern, excluding: draft.id) {
            duplicateWarning = "Another Map Local rule already uses this URL pattern. Patterns must be unique."
            return
        }
        duplicateWarning = nil
        model.updateMapLocalRule(draft)
    }

    /// Coalesces rapid edits so typing does not rewrite the rules file per keystroke.
    private func scheduleCommit() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            self?.commitDraft()
        }
    }

    /// Persists a pending debounced edit immediately, e.g. when the window closes.
    func flushPendingCommit() {
        guard saveTask != nil else { return }
        saveTask?.cancel()
        saveTask = nil
        commitDraft()
    }

    /// Parses the raw HTTP message and applies its status, headers, body, and file path to the draft.
    func parseRawMessage() {
        guard var current = draft else { return }
        do {
            let message = try MapLocalMessageCodec.decode(rawMessage)
            var changed = false
            if current.status != message.status {
                current.status = message.status
                changed = true
            }
            if current.headers != message.headers {
                current.headers = message.headers
                changed = true
            }
            if current.body != message.body {
                current.body = message.body
                changed = true
            }
            if current.source == .file {
                let newPath: String?
                if let path = MapLocalMessageCodec.fileURL(in: message.body) {
                    newPath = path
                } else {
                    let trimmed = message.body.trimmingCharacters(in: .whitespacesAndNewlines)
                    newPath = trimmed.isEmpty ? current.filePath : trimmed
                }
                if newPath != current.filePath {
                    current.filePath = newPath
                    changed = true
                }
            }
            draft = current
            rawError = nil
            if changed {
                model.updateMapLocalRule(current)
            }
            updateJSONWarning()
            refreshFileInfo()
        } catch {
            rawError = (error as? MapLocalMessageError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// Recomputes the JSON warning for the draft body when it looks like JSON.
    func updateJSONWarning() {
        guard let draft, draft.source == .message, JSONBodyValidator.looksLikeJSON(draft.body) else {
            jsonWarning = nil
            return
        }
        jsonWarning = JSONBodyValidator.validate(draft.body)
    }

    /// Pretty-prints the draft body as JSON and writes the result back to the store.
    func formatJSON() {
        guard var current = draft, let formatted = JSONBodyValidator.format(current.body) else { return }
        current.body = formatted
        draft = current
        rawMessage = MapLocalMessageCodec.encode(
            status: current.status,
            reason: "",
            headers: current.headers,
            body: current.body
        )
        model.updateMapLocalRule(current)
        updateJSONWarning()
    }

    /// Switches the draft response source and rewrites the raw message accordingly.
    /// - Parameter source: New response source.
    func setSource(_ source: MapLocalSource) {
        guard var current = draft else { return }
        current.source = source
        if source == .file, let path = current.filePath, !path.isEmpty {
            current.body = "<FILE_URL=\"\(path)\">"
        }
        draft = current
        rawMessage = MapLocalMessageCodec.encode(
            status: current.status,
            reason: "",
            headers: current.headers,
            body: current.body
        )
        rawError = nil
        model.updateMapLocalRule(current)
        updateJSONWarning()
        refreshFileInfo()
    }

    // MARK: - File pickers

    /// Prompts for a local file and serves it as the rule's response body.
    func selectLocalFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose a file to serve for this rule."
        guard panel.runModal() == .OK, let url = panel.url, var current = draft else { return }
        current.source = .file
        current.filePath = url.path
        current.body = "<FILE_URL=\"\(url.path)\">"
        draft = current
        rawMessage = MapLocalMessageCodec.encode(
            status: current.status,
            reason: "",
            headers: current.headers,
            body: current.body
        )
        rawError = nil
        model.updateMapLocalRule(current)
        updateJSONWarning()
        refreshFileInfo()
    }

    /// Prompts for a folder whose files map to URL paths under the rule's pattern.
    func selectDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.message = "Choose a folder to map the URL path under."
        guard panel.runModal() == .OK, let url = panel.url, var current = draft else { return }
        current.source = .directory
        current.directoryPath = url.path
        draft = current
        model.updateMapLocalRule(current)
    }

    /// Prompts for a file and inserts a `<FILE_URL>` reference into the message body.
    func insertFileReference() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.message = "Choose a file to reference with <FILE_URL>."
        guard panel.runModal() == .OK, let url = panel.url, var current = draft else { return }
        current.body = "<FILE_URL=\"\(url.path)\">"
        draft = current
        rawMessage = MapLocalMessageCodec.encode(
            status: current.status,
            reason: "",
            headers: current.headers,
            body: current.body
        )
        rawError = nil
        model.updateMapLocalRule(current)
        updateJSONWarning()
    }

    /// Prompts for the folder used for generated Map Local files.
    func chooseDefaultFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = model.mapLocalDefaultFolder
        panel.message = "Choose the folder for generated Map Local files."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.setMapLocalDefaultFolder(url)
    }

    /// Describes the file at the given path for display in the source controls.
    /// - Parameter path: File system path to inspect.
    /// - Returns: A short status string describing the file, or why it cannot be served.
    func fileInfo(_ path: String) -> String {
        let expanded = (path as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return "File not found. Requests will receive a 502."
        }
        if isDirectory.boolValue {
            return "This is a folder. Choose a file instead."
        }
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.intValue ?? 0
        return "File exists · \(ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file))"
    }

    /// Resolves the file description once per path change instead of on every render.
    private func refreshFileInfo() {
        guard let path = draft?.filePath, !path.isEmpty else {
            fileInfoText = nil
            return
        }
        fileInfoText = fileInfo(path)
    }

    // MARK: - Rule list actions

    /// Appends a new rule with a unique pattern and selects it.
    func addRule() {
        let base = "https://example.com/api/*"
        var pattern = base
        var suffix = 2
        while model.ruleStore.isDuplicatePattern(pattern) {
            pattern = "https://example.com/api-\(suffix)/*"
            suffix += 1
        }
        let rule = MapLocalRule(name: "New Rule", pattern: pattern)
        guard model.addMapLocalRule(rule) else {
            duplicateWarning = "Another Map Local rule already uses this URL pattern. Patterns must be unique."
            return
        }
        select(rule)
    }

    /// Deletes the selected rule and selects the next remaining rule.
    func deleteSelected() {
        guard let id = selectedID else { return }
        let remaining = model.mapLocalRules.filter { $0.id != id }
        model.deleteMapLocalRule(id: id)
        if let next = remaining.first {
            select(next)
        } else {
            selectedID = nil
            draft = nil
            rawMessage = ""
            rawError = nil
            jsonWarning = nil
        }
    }

    /// Reports whether the selected rule can move by the given offset.
    /// - Parameter offset: Number of positions to move, negative for up.
    /// - Returns: `true` when the resulting index stays within the rule list.
    func canMove(by offset: Int) -> Bool {
        guard let id = selectedID,
              let index = model.mapLocalRules.firstIndex(where: { $0.id == id }) else { return false }
        let target = index + offset
        return target >= 0 && target < model.mapLocalRules.count
    }

    /// Moves the selected rule by the given offset within the rule list.
    /// - Parameter offset: Number of positions to move, negative for up.
    func moveSelected(by offset: Int) {
        guard let id = selectedID,
              let index = model.mapLocalRules.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard target >= 0, target < model.mapLocalRules.count else { return }
        model.moveMapLocalRule(from: index, to: target)
    }
}
