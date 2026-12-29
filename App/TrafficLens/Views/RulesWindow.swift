import SwiftUI
import AppKit
import FlowStore
import RuleEngine

struct RulesWindow: View {
    @EnvironmentObject var model: AppModel
    @State private var selectedID: UUID?
    @State private var draft: MapLocalRule?
    @State private var rawMessage = ""
    @State private var rawError: String?
    @State private var jsonWarning: String?
    @State private var duplicateWarning: String?
    @State private var loaded = false

    private let methods = ["Any", "GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"]

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            HSplitView {
                ruleList
                    .frame(minWidth: 260, idealWidth: 300, maxWidth: 380, maxHeight: .infinity)
                editorPane
                    .frame(minWidth: 480, maxHeight: .infinity)
            }
            Divider()
            footer
        }
        .frame(minWidth: 880, minHeight: 580)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            if let requested = model.mapLocalSelectedRuleID,
               let rule = model.mapLocalRules.first(where: { $0.id == requested }) {
                selectedID = rule.id
                loadDraft(rule)
            } else if let first = model.mapLocalRules.first {
                selectedID = first.id
                loadDraft(first)
            }
        }
        .onChange(of: model.mapLocalSelectedRuleID) { _, newValue in
            guard let newValue, let rule = model.mapLocalRules.first(where: { $0.id == newValue }) else { return }
            if selectedID != newValue {
                selectedID = newValue
                loadDraft(rule)
            }
        }
        .onChange(of: selectedID) { _, newValue in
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
                loadDraft(rule)
            }
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Toggle("Enable Map Local", isOn: Binding(
                get: { model.mapLocalEnabled },
                set: { model.setMapLocalEnabled($0) }
            ))
            .toggleStyle(.switch)
            Spacer()
            Text("\(model.mapLocalRules.count) rule\(model.mapLocalRules.count == 1 ? "" : "s")")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
    }

    // MARK: - Rule list

    private var ruleList: some View {
        VStack(spacing: 0) {
            List(selection: $selectedID) {
                ForEach(model.mapLocalRules) { rule in
                    HStack(spacing: 8) {
                        Toggle("", isOn: Binding(
                            get: { rule.isEnabled },
                            set: { enabled in
                                model.setMapLocalRuleEnabled(id: rule.id, isEnabled: enabled)
                                if draft?.id == rule.id {
                                    draft?.isEnabled = enabled
                                }
                            }
                        ))
                        .labelsHidden()
                        .toggleStyle(.checkbox)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(rule.name.isEmpty ? "Untitled Rule" : rule.name)
                                .lineLimit(1)
                            Text(rule.pattern)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(rule.source.title)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    .tag(rule.id)
                }
            }
            .listStyle(.plain)
            Divider()
            HStack(spacing: 4) {
                Button {
                    addRule()
                } label: {
                    Image(systemName: "plus")
                }
                .help("Add rule")

                Button {
                    deleteSelected()
                } label: {
                    Image(systemName: "trash")
                }
                .disabled(selectedID == nil)
                .help("Delete rule")

                Spacer()

                Button {
                    moveSelected(by: -1)
                } label: {
                    Image(systemName: "arrow.up")
                }
                .disabled(!canMove(by: -1))
                .help("Move up")

                Button {
                    moveSelected(by: 1)
                } label: {
                    Image(systemName: "arrow.down")
                }
                .disabled(!canMove(by: 1))
                .help("Move down")
            }
            .buttonStyle(.borderless)
            .padding(8)
        }
    }

    // MARK: - Editor

    @ViewBuilder
    private var editorPane: some View {
        if let rule = draft {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let duplicateWarning {
                        duplicateBanner(duplicateWarning)
                    }
                    if let warning = model.mapLocalWarning(for: rule) {
                        warningBanner(warning, host: rule.host)
                    }
                    nameSection
                    matchSection
                    responseSection
                    delaySection
                    helpText
                }
                .padding(16)
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "arrow.triangle.branch")
                    .font(.system(size: 28))
                    .foregroundStyle(.secondary)
                Text("No rule selected")
                    .font(.headline)
                Text("Add a rule or choose Map Local… from a flow's context menu.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var nameSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Name")
                .font(.caption)
                .foregroundStyle(.secondary)
            TextField("Rule name", text: Binding(
                get: { draft?.name ?? "" },
                set: { draft?.name = $0; commitDraft() }
            ))
            .textFieldStyle(.roundedBorder)
        }
    }

    private var matchSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Match")
                .font(.headline)
            HStack(spacing: 8) {
                TextField("https://api.example.com/v1/*", text: Binding(
                    get: { draft?.pattern ?? "" },
                    set: { draft?.pattern = $0; commitDraft() }
                ))
                .textFieldStyle(.roundedBorder)
                Picker("", selection: Binding(
                    get: { draft?.patternKind ?? .wildcard },
                    set: { draft?.patternKind = $0; commitDraft() }
                )) {
                    ForEach(MapLocalPatternKind.allCases) { kind in
                        Text(kind.title).tag(kind)
                    }
                }
                .labelsHidden()
                .frame(width: 150)
            }
            HStack(spacing: 16) {
                Toggle("Include query string", isOn: Binding(
                    get: { draft?.includeQuery ?? true },
                    set: { draft?.includeQuery = $0; commitDraft() }
                ))
                Picker("Method", selection: Binding(
                    get: { draft?.method ?? "Any" },
                    set: { draft?.method = $0; commitDraft() }
                )) {
                    ForEach(methods, id: \.self) { method in
                        Text(method).tag(method)
                    }
                }
                .frame(width: 180)
            }
            Text("Wildcard uses * for any sequence and ? for one character. The first enabled matching rule wins.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var responseSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Response")
                .font(.headline)
            Picker("Source", selection: Binding(
                get: { draft?.source ?? .message },
                set: { setSource($0) }
            )) {
                ForEach(MapLocalSource.allCases) { source in
                    Text(source.title).tag(source)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()

            sourceControls

            HStack {
                Text("HTTP Message")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if draft?.source == .message {
                    Button("Format JSON") {
                        formatJSON()
                    }
                    .disabled(draft?.body.isEmpty ?? true)
                }
            }
            TextEditor(text: $rawMessage)
                .font(.system(.body, design: .monospaced))
                .frame(minHeight: 220)
                .overlay(
                    RoundedRectangle(cornerRadius: 4)
                        .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                )
                .onChange(of: rawMessage) { _, _ in
                    parseRawMessage()
                }
            Text("Write the status line, headers and body as one HTTP message. Leave a blank line between the headers and the body.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if let rawError {
                Label(rawError, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            if let duplicateWarning {
                Label(duplicateWarning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            if let jsonWarning {
                Label(jsonWarning, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder
    private var sourceControls: some View {
        switch draft?.source ?? .message {
        case .message:
            HStack {
                Button("Insert File Reference…") {
                    insertFileReference()
                }
                Text("A <FILE_URL=\"~/path/file.json\"> line serves that file with the status and headers above it.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        case .file:
            HStack {
                Text(draft?.filePath ?? "No file selected")
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Select Local File…") {
                    selectLocalFile()
                }
            }
            if let path = draft?.filePath, !path.isEmpty {
                Text(fileInfo(path))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("The file is read at request time, so edits apply without re-saving the rule.")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .directory:
            HStack {
                Text(draft?.directoryPath ?? "No folder selected")
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("Select Folder…") {
                    selectDirectory()
                }
            }
            Text("The URL path after the pattern prefix maps to files in this folder. Paths that escape the folder are blocked.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var delaySection: some View {
        HStack(spacing: 8) {
            Text("Delay")
            TextField("0", value: Binding(
                get: { draft?.delayMilliseconds ?? 0 },
                set: { draft?.delayMilliseconds = max(0, $0); commitDraft() }
            ), format: .number)
            .textFieldStyle(.roundedBorder)
            .frame(width: 90)
            Text("milliseconds")
                .foregroundStyle(.secondary)
            Spacer()
        }
    }

    private var helpText: some View {
        Text("If a request does not appear, the client may be serving a cached response. Disable client caching and try again.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func duplicateBanner(_ warning: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            Text(warning)
                .font(.caption)
            Spacer()
        }
        .padding(10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
    }

    private func warningBanner(_ warning: String, host: String?) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 6) {
                Text(warning)
                    .font(.caption)
                if let host {
                    Button("Enable SSL Proxying for \(host)") {
                        model.enableSSLProxying(for: host)
                    }
                    .controlSize(.small)
                }
            }
            Spacer()
        }
        .padding(10)
        .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
    }

    // MARK: - Footer

    private var footer: some View {
        HStack(spacing: 8) {
            Text("Generated files folder:")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(model.mapLocalDefaultFolder.path)
                .font(.system(.caption, design: .monospaced))
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Button("Choose…") {
                chooseDefaultFolder()
            }
            .controlSize(.small)
            Button("Reveal in Finder") {
                model.revealMapLocalDefaultFolder()
            }
            .controlSize(.small)
        }
        .padding(10)
    }

    // MARK: - Actions

    private func loadDraft(_ rule: MapLocalRule) {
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
    }

    private func commitDraft() {
        guard let draft else { return }
        if model.ruleStore.isDuplicatePattern(draft.pattern, excluding: draft.id) {
            duplicateWarning = "Another Map Local rule already uses this URL pattern. Patterns must be unique."
            return
        }
        duplicateWarning = nil
        model.updateMapLocalRule(draft)
    }

    private func parseRawMessage() {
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
        } catch {
            rawError = (error as? MapLocalMessageError)?.errorDescription ?? error.localizedDescription
        }
    }

    private func updateJSONWarning() {
        guard let draft, draft.source == .message, JSONBodyValidator.looksLikeJSON(draft.body) else {
            jsonWarning = nil
            return
        }
        jsonWarning = JSONBodyValidator.validate(draft.body)
    }

    private func formatJSON() {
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

    private func setSource(_ source: MapLocalSource) {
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
    }

    private func selectLocalFile() {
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
    }

    private func selectDirectory() {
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

    private func insertFileReference() {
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

    private func chooseDefaultFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = model.mapLocalDefaultFolder
        panel.message = "Choose the folder for generated Map Local files."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        model.setMapLocalDefaultFolder(url)
    }

    private func fileInfo(_ path: String) -> String {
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

    private func addRule() {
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
        selectedID = rule.id
        loadDraft(rule)
    }

    private func deleteSelected() {
        guard let id = selectedID else { return }
        let remaining = model.mapLocalRules.filter { $0.id != id }
        model.deleteMapLocalRule(id: id)
        if let next = remaining.first {
            selectedID = next.id
            loadDraft(next)
        } else {
            selectedID = nil
            draft = nil
            rawMessage = ""
            rawError = nil
            jsonWarning = nil
        }
    }

    private func canMove(by offset: Int) -> Bool {
        guard let id = selectedID,
              let index = model.mapLocalRules.firstIndex(where: { $0.id == id }) else { return false }
        let target = index + offset
        return target >= 0 && target < model.mapLocalRules.count
    }

    private func moveSelected(by offset: Int) {
        guard let id = selectedID,
              let index = model.mapLocalRules.firstIndex(where: { $0.id == id }) else { return }
        let target = index + offset
        guard target >= 0, target < model.mapLocalRules.count else { return }
        model.moveMapLocalRule(from: index, to: target)
    }
}
