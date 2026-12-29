import Foundation
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import FlowStore
import ProxyCore
import CertificateKit
import SimulatorKit
import RequestSender
import RuleEngine

enum CertificateExportFormat {
    case pem
    case der
}

enum InspectorLayout: String, CaseIterable, Identifiable {
    case horizontal
    case vertical

    var id: String { rawValue }

    var title: String {
        switch self {
        case .horizontal: return "Side by Side"
        case .vertical: return "Stacked"
        }
    }

    var symbol: String {
        switch self {
        case .horizontal: return "rectangle.split.2x1"
        case .vertical: return "rectangle.split.1x2"
        }
    }
}

struct SourceGroup: Identifiable, Hashable {
    var name: String
    var count: Int
    var id: String { name }
}

enum FlowTableChange {
    case reload
    case insert(row: Int)
    case update(row: Int)
    case remove(row: Int)
    case clear
}

@MainActor
final class AppModel: ObservableObject {
    let store: FlowStore
    let certificateAuthority: CertificateAuthority
    let trustManager: TrustManager
    let sslProxying: SSLProxyingRulesStore
    let systemProxy: SystemProxyController
    let simulatorService: SimulatorService
    let requestSender: RequestSender
    let ruleStore: RuleStore
    let savedCallStore: SavedAPICallStore

    // Flow data. Kept out of @Published so live traffic does not re-render
    // every SwiftUI view; the table controller reads these directly.
    private(set) var flows: [Flow] = []
    private(set) var visibleFlows: [Flow] = []
    private var flowIndex: [Int: Int] = [:]
    private var visibleIndex: [Int: Int] = [:]
    private var appCounts: [String: Int] = [:]
    private var domainCounts: [String: Int] = [:]

    @Published private(set) var flowCount = 0
    @Published private(set) var visibleCount = 0
    @Published private(set) var pinnedCount = 0
    @Published private(set) var appGroups: [SourceGroup] = []
    @Published private(set) var domainGroups: [SourceGroup] = []
    @Published private(set) var selectedFlow: Flow?
    @Published var selectedFlowIDs: Set<Int> = [] {
        didSet { scheduleSelectedFlowUpdate() }
    }

    @Published var filter = FlowFilter() {
        didSet {
            guard filter != oldValue else { return }
            scheduleApplyFilter()
        }
    }
    @Published var sourceSelection: SourceSelection = .all {
        didSet {
            guard sourceSelection != oldValue else { return }
            selectedSavedCallID = nil
            selectedSavedCall = nil
            filter.source = sourceSelection
        }
    }

    @Published var isRecording = true
    @Published var keychainAccessRequired = false
    @Published var keychainMessage: String?
    @Published var isProxyRunning = false
    @Published var listenPort = 9090
    @Published var proxyError: String?
    @Published var showPortError = false
    @Published var showSidebar = true
    @Published var inspectorLayout: InspectorLayout = .horizontal
    @Published var activeTools: [String] = []

    @Published private(set) var certificateInfo: CertificateInfo?
    @Published private(set) var certificateStatus: CertificateStatus = .notCreated
    @Published var certificateMessage: String?
    @Published var certificateError: String?
    @Published var sslProxyingConfiguration = SSLProxyingConfiguration()

    @Published var isSystemProxyOn = false
    @Published var systemProxyError: String?
    @Published var systemProxyMessage: String?

    @Published var simulatorDevices: [SimulatorDevice] = []
    @Published var selectedSimulatorIDs: Set<String> = []
    @Published var simulatorResults: [String: String] = [:]
    @Published var simulatorError: String?
    @Published var simulatorMessage: String?
    @Published var isPreparingSimulators = false
    @Published var isRebootingSimulators = false
    @Published var xcrunAvailable = true

    @Published var editRepeatRequestID: Int?

    @Published private(set) var mapLocalRules: [MapLocalRule] = []
    @Published private(set) var mapLocalEnabled = true
    @Published private(set) var mapLocalDefaultFolder: URL = RuleStore.defaultFolderURL
    @Published var mapLocalSelectedRuleID: UUID?
    @Published var rulesWindowRequest = 0

    @Published private(set) var savedCalls: [SavedAPICall] = []
    @Published private(set) var selectedSavedCall: SavedAPICall?
    @Published var selectedSavedCallID: UUID? {
        didSet {
            guard selectedSavedCallID != oldValue else { return }
            selectedSavedCall = savedCalls.first { $0.id == selectedSavedCallID }
        }
    }
    @Published var savedCallMessage: String?

    weak var tableController: FlowTableController?

    private var proxy: ProxyServer?
    private var eventTask: Task<Void, Never>?
    private var isApplyFilterScheduled = false
    private var isSelectedFlowUpdateScheduled = false
    private var savedCallMessageTask: Task<Void, Never>?

    init(
        store: FlowStore = FlowStore(),
        certificateAuthority: CertificateAuthority = .shared,
        trustManager: TrustManager = .shared,
        sslProxying: SSLProxyingRulesStore = SSLProxyingRulesStore(),
        systemProxy: SystemProxyController = .shared,
        simulatorService: SimulatorService = .shared,
        ruleStore: RuleStore = RuleStore(),
        savedCallStore: SavedAPICallStore = SavedAPICallStore()
    ) {
        self.store = store
        self.certificateAuthority = certificateAuthority
        self.trustManager = trustManager
        self.sslProxying = sslProxying
        self.systemProxy = systemProxy
        self.simulatorService = simulatorService
        self.ruleStore = ruleStore
        self.savedCallStore = savedCallStore
        self.requestSender = RequestSender(store: store)
        self.sslProxyingConfiguration = sslProxying.configuration
        self.certificateInfo = certificateAuthority.loadExisting()
        self.certificateStatus = trustManager.status(for: certificateInfo)
        self.requestSender.mapLocalHandler = { [ruleStore] request in
            guard let override = ruleStore.override(for: request) else { return nil }
            return MapLocalResponse(
                ruleName: override.ruleName,
                status: override.status,
                reason: override.reason,
                headers: override.headers,
                body: override.body,
                delayMilliseconds: override.delayMilliseconds,
                errorMessage: override.errorMessage
            )
        }
        refreshMapLocalRules()
        savedCalls = savedCallStore.calls
    }

    private var sslProxyingURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("TrafficLens", isDirectory: true)
            .appendingPathComponent("ssl-proxying.json")
    }

    var listenAddress: String {
        "127.0.0.1:\(listenPort)"
    }

    // MARK: - Lifecycle

    func start() async {
        await restoreSystemProxyIfNeeded()
        sslProxying.load(from: sslProxyingURL)
        sslProxyingConfiguration = sslProxying.configuration
        ruleStore.load()
        refreshMapLocalRules()
        savedCallStore.load()
        savedCalls = savedCallStore.calls
        refreshCertificateStatus()
        let hasKeychainAccess = certificateAuthority.hasKeychainAccess()
        keychainAccessRequired = !hasKeychainAccess
        if hasKeychainAccess {
            keychainMessage = nil
        } else {
            isRecording = false
            keychainMessage = "Keychain access is required to record traffic. Click Start Recording to grant access."
        }
        updateActiveTools()
        if eventTask == nil {
            eventTask = Task { [weak self] in
                guard let self else { return }
                for await event in self.store.events() {
                    self.handle(event)
                }
            }
        }
        await startProxy(port: listenPort)
        refreshSystemProxyState()
    }

    func startProxy(port: Int) async {
        await proxy?.stop()
        proxy = nil
        let server = ProxyServer(
            store: store,
            configuration: ProxyConfiguration(
                port: port,
                isRecording: isRecording,
                isDecryptionEnabled: !keychainAccessRequired
            ),
            certificateAuthority: certificateAuthority,
            sslProxying: sslProxying,
            mapLocal: ruleStore
        )
        do {
            let bound = try await server.start()
            proxy = server
            listenPort = bound
            isProxyRunning = true
            proxyError = nil
            showPortError = false
        } catch {
            proxy = nil
            isProxyRunning = false
            proxyError = (error as? ProxyError)?.errorDescription ?? error.localizedDescription
            showPortError = true
        }
    }

    func shutdown() {
        if isSystemProxyOn {
            try? systemProxy.disableSync()
        }
        savedCallMessageTask?.cancel()
        savedCallMessageTask = nil
        eventTask?.cancel()
        eventTask = nil
        store.cleanupTemporaryFiles()
        let server = proxy
        proxy = nil
        Task {
            await server?.stop()
        }
    }

    // MARK: - Actions

    func toggleRecording() {
        if !isRecording && keychainAccessRequired {
            startRecordingWithKeychainAccess()
            return
        }
        isRecording.toggle()
        proxy?.isRecording = isRecording
    }

    /// Prompts for keychain access (if needed) and starts recording once the
    /// root CA private key can be used for signing.
    func startRecordingWithKeychainAccess() {
        guard certificateAuthority.requestKeychainAccess() else {
            keychainMessage = "Keychain access was not granted. Recording is still off."
            return
        }
        keychainAccessRequired = false
        keychainMessage = nil
        isRecording = true
        proxy?.isRecording = true
        proxy?.isDecryptionEnabled = true
        refreshCertificateStatus()
    }

    func clearFlows() {
        store.clear()
    }

    func deleteFlows(ids: [Int]) {
        store.delete(ids: ids)
    }

    func togglePin(ids: [Int]) {
        for id in ids {
            let pinned = store.flow(id: id)?.isPinned ?? false
            store.setPinned(id: id, pinned: !pinned)
        }
    }

    func flow(id: Int) -> Flow? {
        guard let index = flowIndex[id] else { return nil }
        return flows[index]
    }

    func applyFilter() {
        if sourceSelection == .savedAll {
            visibleFlows = []
            visibleIndex = [:]
            visibleCount = 0
            tableController?.apply(.reload)
            updateSelectedFlow()
            return
        }
        visibleFlows = flows.filter { filter.matches($0) }
        visibleIndex = Dictionary(uniqueKeysWithValues: visibleFlows.enumerated().map { ($1.id, $0) })
        visibleCount = visibleFlows.count
        tableController?.apply(.reload)
        updateSelectedFlow()
    }

    // Filter and selection changes can originate inside SwiftUI view updates
    // (binding setters, pickers, table selection callbacks). Coalesce the
    // derived-state updates and run them on the next run loop turn so their
    // @Published mutations happen outside the view update pass.
    private func scheduleApplyFilter() {
        guard !isApplyFilterScheduled else { return }
        isApplyFilterScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isApplyFilterScheduled = false
            self.applyFilter()
        }
    }

    private func scheduleSelectedFlowUpdate() {
        guard !isSelectedFlowUpdateScheduled else { return }
        isSelectedFlowUpdateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isSelectedFlowUpdateScheduled = false
            self.updateSelectedFlow()
        }
    }

    // MARK: - Certificates

    func refreshCertificateStatus() {
        certificateInfo = certificateAuthority.currentInfo() ?? certificateAuthority.loadExisting()
        certificateStatus = trustManager.status(for: certificateInfo)
    }

    func createCertificateIfNeeded() {
        do {
            let info = try certificateAuthority.ensureCA()
            certificateInfo = info
            certificateStatus = trustManager.status(for: info)
        } catch {
            certificateError = error.localizedDescription
        }
    }

    func installAndTrust() async {
        certificateError = nil
        certificateMessage = nil
        do {
            let info = try certificateAuthority.ensureCA()
            certificateInfo = info
            let status = try await trustManager.installAndTrust(pem: info.pem)
            certificateStatus = status
            if status == .trusted {
                certificateMessage = "Installed and trusted."
            } else {
                certificateMessage = "The certificate was added, but macOS still reports it as \(status.title)."
            }
        } catch CertificateKitError.userCancelled {
            certificateMessage = "Cancelled. Nothing was changed."
            refreshCertificateStatus()
        } catch {
            certificateError = error.localizedDescription
            refreshCertificateStatus()
        }
    }

    func addToKeychainWithoutTrust() async {
        certificateError = nil
        certificateMessage = nil
        do {
            let info = try certificateAuthority.ensureCA()
            certificateInfo = info
            try await trustManager.addToLoginKeychain(pem: info.pem)
            certificateStatus = trustManager.status(for: info)
            certificateMessage = "Added to the login keychain. Follow the steps to set Always Trust in Keychain Access."
        } catch {
            certificateError = error.localizedDescription
        }
    }

    func resetCertificates() async {
        certificateError = nil
        certificateMessage = nil
        do {
            if let info = certificateInfo {
                try? await trustManager.removeTrust(pem: info.pem)
            }
            try certificateAuthority.reset()
            certificateInfo = nil
            certificateStatus = .notCreated
            certificateMessage = "Certificates removed. Reinstall the certificate on each Simulator."
        } catch {
            certificateError = error.localizedDescription
        }
    }

    func exportCertificate(format: CertificateExportFormat) {
        guard let info = certificateInfo else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = format == .pem ? "trafficlens-ca.pem" : "trafficlens-ca.der"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            switch format {
            case .pem:
                try CertificateExporter.writePEM(der: info.derBytes, to: url)
            case .der:
                try CertificateExporter.writeDER(der: info.derBytes, to: url)
            }
            certificateMessage = "Exported to \(url.lastPathComponent)."
        } catch {
            certificateError = error.localizedDescription
        }
    }

    // MARK: - SSL Proxying

    func updateSSLProxying(_ configuration: SSLProxyingConfiguration) {
        let sanitized = configuration.deduplicated()
        sslProxyingConfiguration = sanitized
        sslProxying.configuration = sanitized
        sslProxying.save(to: sslProxyingURL)
        updateActiveTools()
    }

    func isSSLProxyingEnabled(for host: String) -> Bool {
        let normalized = host.lowercased()
        return sslProxyingConfiguration.include.contains { rule in
            !rule.isApp && rule.isEnabled && rule.pattern.lowercased() == normalized
        }
    }

    func enableSSLProxying(for host: String) {
        guard !isSSLProxyingEnabled(for: host) else { return }
        var configuration = sslProxyingConfiguration
        let normalized = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let index = configuration.include.firstIndex(where: { !$0.isApp && $0.normalizedPattern == normalized }) {
            configuration.include[index].isEnabled = true
        } else {
            configuration.include.append(SSLProxyingRule(pattern: host))
        }
        updateSSLProxying(configuration)
    }

    func disableSSLProxying(for host: String) {
        var configuration = sslProxyingConfiguration
        let normalized = host.lowercased()
        configuration.include.removeAll { !$0.isApp && $0.pattern.lowercased() == normalized }
        updateSSLProxying(configuration)
    }

    private func updateActiveTools() {
        var tools: [String] = []
        if sslProxyingConfiguration.isEnabled && !sslProxyingConfiguration.include.isEmpty {
            tools.append("SSL Proxying")
        }
        if ruleStore.isEnabled && !ruleStore.rules.isEmpty {
            tools.append("Map Local")
        }
        activeTools = tools
    }

    // MARK: - System proxy

    func toggleSystemProxy() async {
        if isSystemProxyOn {
            await disableSystemProxy()
        } else {
            await enableSystemProxy()
        }
    }

    func enableSystemProxy() async {
        systemProxyError = nil
        systemProxyMessage = nil
        guard isProxyRunning else {
            systemProxyError = "Start the proxy before turning on the system proxy."
            return
        }
        do {
            try await systemProxy.enable(host: "127.0.0.1", port: listenPort)
            isSystemProxyOn = true
            systemProxyMessage = "System HTTP and HTTPS proxy set to 127.0.0.1:\(listenPort)."
        } catch {
            systemProxyError = (error as? SystemProxyError)?.errorDescription ?? error.localizedDescription
            refreshSystemProxyState()
        }
    }

    func disableSystemProxy() async {
        systemProxyError = nil
        systemProxyMessage = nil
        do {
            try await systemProxy.disable()
            isSystemProxyOn = false
            systemProxyMessage = "System proxy restored."
        } catch {
            systemProxyError = (error as? SystemProxyError)?.errorDescription ?? error.localizedDescription
            refreshSystemProxyState()
        }
    }

    func restoreSystemProxyIfNeeded() async {
        do {
            try await systemProxy.restoreIfNeededOnLaunch()
        } catch {
            systemProxyError = (error as? SystemProxyError)?.errorDescription ?? error.localizedDescription
        }
        refreshSystemProxyState()
    }

    func refreshSystemProxyState() {
        isSystemProxyOn = (try? systemProxy.isProxyActive(host: "127.0.0.1", port: listenPort)) ?? false
    }

    // MARK: - Simulators

    func refreshSimulators() async {
        simulatorError = nil
        xcrunAvailable = await simulatorService.isXcrunAvailable()
        guard xcrunAvailable else {
            simulatorError = SimulatorError.xcrunMissing.errorDescription
            return
        }
        do {
            let devices = try await simulatorService.listDevices()
            simulatorDevices = devices
            if selectedSimulatorIDs.isEmpty {
                selectedSimulatorIDs = Set(devices.filter { $0.isBooted && $0.isAvailable }.map(\.udid))
            }
        } catch {
            simulatorError = (error as? SimulatorError)?.errorDescription ?? error.localizedDescription
        }
    }

    func prepareSimulators() async {
        simulatorError = nil
        simulatorMessage = nil
        simulatorResults = [:]
        isPreparingSimulators = true
        defer { isPreparingSimulators = false }
        do {
            let info = try certificateAuthority.ensureCA()
            certificateInfo = info
            let pemURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("TrafficLens", isDirectory: true)
                .appendingPathComponent("trafficlens-ca.pem")
            try FileManager.default.createDirectory(at: pemURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            try info.pem.write(to: pemURL, atomically: true, encoding: .utf8)

            let devices = try await simulatorService.listDevices()
            simulatorDevices = devices
            let selected = devices.filter { selectedSimulatorIDs.contains($0.udid) && $0.isAvailable }
            guard !selected.isEmpty else {
                simulatorError = "Select at least one available Simulator."
                return
            }
            for device in selected {
                do {
                    if device.isShutdown {
                        try await simulatorService.boot(udid: device.udid)
                    }
                    try await simulatorService.installRootCertificate(udid: device.udid, certificatePath: pemURL.path)
                    simulatorResults[device.udid] = "Installed"
                } catch {
                    simulatorResults[device.udid] = (error as? SimulatorError)?.errorDescription ?? error.localizedDescription
                }
            }
            simulatorMessage = "Certificate installed. Reboot the Simulators so they load it."
            await refreshSimulators()
        } catch {
            simulatorError = (error as? SimulatorError)?.errorDescription ?? error.localizedDescription
        }
    }

    func rebootSimulators() async {
        simulatorError = nil
        simulatorMessage = nil
        isRebootingSimulators = true
        defer { isRebootingSimulators = false }
        let devices = simulatorDevices.filter { selectedSimulatorIDs.contains($0.udid) && $0.isAvailable }
        guard !devices.isEmpty else {
            simulatorError = "Select at least one available Simulator."
            return
        }
        for device in devices {
            do {
                try await simulatorService.reboot(udid: device.udid)
                simulatorResults[device.udid] = "Rebooted"
            } catch {
                simulatorResults[device.udid] = (error as? SimulatorError)?.errorDescription ?? error.localizedDescription
            }
        }
        simulatorMessage = "Simulators rebooted."
        await refreshSimulators()
    }

    // MARK: - Edit and Repeat

    func requestEditRepeat(flowID: Int?) {
        guard let flowID else { return }
        editRepeatRequestID = flowID
    }

    func sendDraft(_ draft: RequestDraft) async -> Flow? {
        do {
            return try await requestSender.send(draft)
        } catch {
            return nil
        }
    }

    func repeatFlow(_ flow: Flow) {
        let draft = RequestDraft.from(flow: flow)
        Task {
            _ = try? await requestSender.send(draft)
        }
    }

    // MARK: - Map Local

    func refreshMapLocalRules() {
        mapLocalRules = ruleStore.rules
        mapLocalEnabled = ruleStore.isEnabled
        mapLocalDefaultFolder = ruleStore.defaultFolder
        updateActiveTools()
    }

    func setMapLocalEnabled(_ enabled: Bool) {
        ruleStore.isEnabled = enabled
        refreshMapLocalRules()
    }

    @discardableResult
    func addMapLocalRule(_ rule: MapLocalRule) -> Bool {
        let added = ruleStore.add(rule)
        if added {
            mapLocalSelectedRuleID = rule.id
        }
        refreshMapLocalRules()
        return added
    }

    @discardableResult
    func updateMapLocalRule(_ rule: MapLocalRule) -> Bool {
        let updated = ruleStore.update(rule)
        refreshMapLocalRules()
        return updated
    }

    func deleteMapLocalRule(id: UUID) {
        ruleStore.delete(id: id)
        if mapLocalSelectedRuleID == id {
            mapLocalSelectedRuleID = nil
        }
        refreshMapLocalRules()
    }

    func moveMapLocalRule(from: Int, to: Int) {
        ruleStore.move(from: from, to: to)
        refreshMapLocalRules()
    }

    func setMapLocalRuleEnabled(id: UUID, isEnabled: Bool) {
        ruleStore.setEnabled(id: id, isEnabled: isEnabled)
        refreshMapLocalRules()
    }

    func setMapLocalDefaultFolder(_ url: URL) {
        ruleStore.defaultFolder = url
        refreshMapLocalRules()
    }

    func revealMapLocalDefaultFolder() {
        let folder = ruleStore.ensureDefaultFolder()
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    /// Opens the rules window. When a flow is supplied (flow context menu),
    /// selects an existing rule for the same request or creates one pre-filled
    /// from the flow. Tools > Map Local… passes nil so opening the window never
    /// recreates a rule the user deleted.
    func requestMapLocal(flowID: Int?) {
        if let flowID, let flow = flow(id: flowID) {
            let normalized = flow.request.url.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let existing = ruleStore.rules.first(where: { $0.normalizedPattern == normalized }) {
                mapLocalSelectedRuleID = existing.id
            } else {
                let rule = makeMapLocalRule(from: flow)
                ruleStore.add(rule)
                mapLocalSelectedRuleID = rule.id
                refreshMapLocalRules()
            }
        }
        rulesWindowRequest += 1
    }

    func makeMapLocalRule(from flow: Flow) -> MapLocalRule {
        let status = flow.response?.status ?? 200
        let headers = (flow.response?.headers ?? []).filter { header in
            let lower = header.name.lowercased()
            return lower != "content-length" && lower != "transfer-encoding" && lower != "content-encoding"
        }
        var body = ""
        var source: MapLocalSource = .message
        var filePath: String?
        if let storage = flow.response?.body, let data = storage.data(), !data.isEmpty {
            if let text = String(data: data, encoding: .utf8) {
                body = text
            } else {
                // Binary bodies are written to the default folder and referenced
                // as a local file so the rule stays editable.
                let folder = ruleStore.ensureDefaultFolder()
                let ext = fileExtension(for: flow.contentType)
                let url = folder.appendingPathComponent("flow-\(flow.id).\(ext)")
                if (try? data.write(to: url, options: .atomic)) != nil {
                    source = .file
                    filePath = url.path
                    body = "<FILE_URL=\"\(url.path)\">"
                }
            }
        }
        return MapLocalRule(
            name: "Map \(flow.request.method) \(flow.path)",
            pattern: flow.request.url,
            patternKind: .wildcard,
            includeQuery: true,
            method: flow.request.method,
            source: source,
            status: status,
            headers: headers,
            body: body,
            filePath: filePath
        )
    }

    /// Returns a warning when a rule matches HTTPS but SSL Proxying is not
    /// enabled for its host.
    func mapLocalWarning(for rule: MapLocalRule) -> String? {
        guard rule.isHTTPS, let host = rule.host else { return nil }
        if sslProxying.shouldDecrypt(host: host, clientApp: "") {
            return nil
        }
        return "This rule matches HTTPS on \(host), but SSL Proxying is not enabled for that host. Enable SSL Proxying or the request will be tunnelled and the rule will not apply."
    }

    private func fileExtension(for contentType: String?) -> String {
        guard let contentType else { return "bin" }
        let mime = contentType.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? contentType
        if let ext = UTType(mimeType: mime)?.preferredFilenameExtension, !ext.isEmpty {
            return ext
        }
        return "bin"
    }

    // MARK: - Saved API calls

    func saveAPICall(flow: Flow) {
        guard let saved = savedCallStore.save(flow: flow) else {
            showSavedCallMessage("Could not save the request.")
            return
        }
        savedCalls = savedCallStore.calls
        showSavedCallMessage("Saved \(saved.name)")
    }

    private func showSavedCallMessage(_ message: String) {
        savedCallMessage = message
        savedCallMessageTask?.cancel()
        savedCallMessageTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.savedCallMessage = nil
        }
    }

    func deleteSavedCall(id: UUID) {
        savedCallStore.delete(id: id)
        savedCalls = savedCallStore.calls
        if selectedSavedCallID == id {
            selectedSavedCallID = nil
        }
        if selectedSavedCall?.id == id {
            selectedSavedCall = nil
        }
    }

    func revealSavedCallInFinder(id: UUID) {
        NSWorkspace.shared.activateFileViewerSelecting([savedCallStore.fileURL(for: id)])
    }

    // MARK: - Store events

    private func handle(_ event: FlowStore.Event) {
        switch event {
        case .upsert(let flow):
            let _ /*isNew*/ = flowIndex[flow.id] == nil
            if let index = flowIndex[flow.id] {
                let old = flows[index]
                flows[index] = flow
                if old.clientApp != flow.clientApp || old.host != flow.host || old.isPinned != flow.isPinned {
                    removeFromGroups(old)
                    addToGroups(flow)
                    publishGroups()
                }
            } else {
                flowIndex[flow.id] = flows.count
                flows.append(flow)
                addToGroups(flow)
                publishGroups()
            }

            if filter.matches(flow) {
                if let index = visibleIndex[flow.id] {
                    visibleFlows[index] = flow
                    tableController?.apply(.update(row: index))
                } else {
                    visibleIndex[flow.id] = visibleFlows.count
                    visibleFlows.append(flow)
                    tableController?.apply(.insert(row: visibleFlows.count - 1))
                }
            } else if let index = visibleIndex[flow.id] {
                visibleFlows.remove(at: index)
                visibleIndex.removeValue(forKey: flow.id)
                rebuildVisibleIndex(from: index)
                tableController?.apply(.remove(row: index))
            }

            visibleCount = visibleFlows.count
            if selectedFlowIDs.contains(flow.id) {
                updateSelectedFlow()
            }

        case .remove(let ids):
            for id in ids {
                if let index = flowIndex.removeValue(forKey: id) {
                    let removed = flows.remove(at: index)
                    removeFromGroups(removed)
                    rebuildFlowIndex(from: index)
                }
                if let index = visibleIndex.removeValue(forKey: id) {
                    visibleFlows.remove(at: index)
                    rebuildVisibleIndex(from: index)
                    tableController?.apply(.remove(row: index))
                }
                selectedFlowIDs.remove(id)
            }
            visibleCount = visibleFlows.count
            publishGroups()
            updateSelectedFlow()

        case .clear:
            flows.removeAll()
            visibleFlows.removeAll()
            flowIndex.removeAll()
            visibleIndex.removeAll()
            appCounts.removeAll()
            domainCounts.removeAll()
            pinnedCount = 0
            selectedFlowIDs.removeAll()
            selectedFlow = nil
            visibleCount = 0
            tableController?.apply(.clear)
            publishGroups()
        }
    }

    private func rebuildFlowIndex(from start: Int) {
        guard start < flows.count else { return }
        for index in start..<flows.count {
            flowIndex[flows[index].id] = index
        }
    }

    private func rebuildVisibleIndex(from start: Int) {
        guard start < visibleFlows.count else { return }
        for index in start..<visibleFlows.count {
            visibleIndex[visibleFlows[index].id] = index
        }
    }

    private func addToGroups(_ flow: Flow) {
        appCounts[flow.clientApp, default: 0] += 1
        let host = flow.host
        if !host.isEmpty {
            domainCounts[host, default: 0] += 1
        }
        if flow.isPinned {
            pinnedCount += 1
        }
    }

    private func removeFromGroups(_ flow: Flow) {
        if let count = appCounts[flow.clientApp] {
            if count <= 1 {
                appCounts.removeValue(forKey: flow.clientApp)
            } else {
                appCounts[flow.clientApp] = count - 1
            }
        }
        let host = flow.host
        if !host.isEmpty, let count = domainCounts[host] {
            if count <= 1 {
                domainCounts.removeValue(forKey: host)
            } else {
                domainCounts[host] = count - 1
            }
        }
        if flow.isPinned {
            pinnedCount = max(0, pinnedCount - 1)
        }
    }

    private func publishGroups() {
        appGroups = appCounts
            .map { SourceGroup(name: $0.key, count: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        domainGroups = domainCounts
            .map { SourceGroup(name: $0.key, count: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        flowCount = flows.count
    }

    private func updateSelectedFlow() {
        if sourceSelection == .savedAll {
            selectedFlow = nil
            return
        }
        if let flow = visibleFlows.first(where: { selectedFlowIDs.contains($0.id) }) {
            selectedFlow = flow
        } else if let id = selectedFlowIDs.first, let index = flowIndex[id] {
            selectedFlow = flows[index]
        } else {
            selectedFlow = nil
        }
    }
}
