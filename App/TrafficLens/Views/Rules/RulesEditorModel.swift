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
    var selectedID: UUID?
    var draft: MapLocalRule?
    var rawMessage = ""
    var rawError: String?
    var jsonWarning: String?
    var duplicateWarning: String?

    static let methods = ["Any", "GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"]

    /// Cached description of the selected local file, refreshed when the path changes.
    private(set) var fileInfoText: String?

    private let model: AppModel
    private var loaded = false
    private var saveTask: Task<Void, Never>?

    init(model: AppModel) {
        self.model = model
    }

    // MARK: - Draft projections

    var draftName: String {
        get { draft?.name ?? "" }
        set { draft?.name = newValue; scheduleCommit() }
    }

    var draftPattern: String {
        get { draft?.pattern ?? "" }
        set { draft?.pattern = newValue; scheduleCommit() }
    }

    var draftPatternKind: MapLocalPatternKind {
        get { draft?.patternKind ?? .wildcard }
        set { draft?.patternKind = newValue; scheduleCommit() }
    }

    var draftIncludeQuery: Bool {
        get { draft?.includeQuery ?? true }
        set { draft?.includeQuery = newValue; scheduleCommit() }
    }

    var draftMethod: String {
        get { draft?.method ?? "Any" }
        set { draft?.method = newValue; scheduleCommit() }
    }

    var draftDelayMilliseconds: Int {
        get { draft?.delayMilliseconds ?? 0 }
        set { draft?.delayMilliseconds = max(0, newValue); scheduleCommit() }
    }

    var draftSource: MapLocalSource {
        get { draft?.source ?? .message }
        set { setSource(newValue) }
    }

    // MARK: - Selection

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

    func select(_ rule: MapLocalRule) {
        flushPendingCommit()
        selectedID = rule.id
        loadDraft(rule)
    }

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

    func updateJSONWarning() {
        guard let draft, draft.source == .message, JSONBodyValidator.looksLikeJSON(draft.body) else {
            jsonWarning = nil
            return
        }
        jsonWarning = JSONBodyValidator.validate(draft.body)
    }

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

    func canMove(by offset: Int) -> Bool {
        guard let id = selectedID,
              let index = model.mapLocalRules.firstIndex(where: { $0.id == id }) else { return false }
        let target = index + offset
        return target >= 0 && target < model.mapLocalRules.count
    }

    func moveSelected(by offset: Int) {
        guard let id = selectedID,
              let index = model.mapLocalRules.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard target >= 0, target < model.mapLocalRules.count else { return }
        model.moveMapLocalRule(from: index, to: target)
    }
}
