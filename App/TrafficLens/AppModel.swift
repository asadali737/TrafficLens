//
//  AppModel.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Observation
import SwiftUI
import AppKit
import UniformTypeIdentifiers
import FlowStore
import ProxyCore
import CertificateKit
import SimulatorKit
import RequestSender
import RuleEngine

@MainActor
@Observable
/// Root observable model that owns the proxy, certificates, rules, and captured traffic.
final class AppModel {
    /// Store holding every captured flow.
    let store: FlowStore
    /// Authority that creates and loads the TrafficLens root certificate.
    let certificateAuthority: CertificateAuthority
    /// Manager that reports and changes trust for the root certificate.
    let trustManager: TrustManager
    /// Persisted configuration for hosts that should be decrypted.
    let sslProxying: SSLProxyingRulesStore
    /// Controller for the macOS system-wide HTTP and HTTPS proxy.
    let systemProxy: SystemProxyController
    /// Service used to boot Simulators and install the root certificate on them.
    let simulatorService: SimulatorService
    /// Sender used by Edit and Repeat to replay requests.
    let requestSender: RequestSender
    /// Store of Map Local rules.
    let ruleStore: RuleStore
    /// Store of saved API calls.
    let savedCallStore: SavedAPICallStore

    // Flow data. Kept out of observable state so live traffic does not
    // re-render every SwiftUI view; the table controller reads these directly.
    /// All captured flows in capture order.
    @ObservationIgnored private(set) var flows: [Flow] = []
    /// Flows that pass the current filter, in display order.
    @ObservationIgnored private(set) var visibleFlows: [Flow] = []
    /// Maps a flow identifier to its index in `flows`.
    @ObservationIgnored private var flowIndex: [Int: Int] = [:]
    /// Maps a flow identifier to its index in `visibleFlows`.
    @ObservationIgnored private var visibleIndex: [Int: Int] = [:]
    /// Number of flows seen per client app, keyed by app name.
    @ObservationIgnored private var appCounts: [String: Int] = [:]
    /// Number of flows seen per host, keyed by host name.
    @ObservationIgnored private var domainCounts: [String: Int] = [:]

    /// Total number of captured flows.
    private(set) var flowCount = 0
    /// Number of flows that pass the current filter.
    private(set) var visibleCount = 0
    /// Sidebar groups built from `appCounts`.
    private(set) var appGroups: [SourceGroup] = []
    /// Sidebar groups built from `domainCounts`.
    private(set) var domainGroups: [SourceGroup] = []
    /// Flow currently shown in the inspector.
    private(set) var selectedFlow: Flow?
    /// Identifiers of the rows selected in the flow table.
    var selectedFlowIDs: Set<Int> = [] {
        didSet { scheduleSelectedFlowUpdate() }
    }

    /// User defaults key used to persist the pinned host list.
    private static let pinnedDomainsKey = "pinnedDomains"

    /// Hosts pinned from the sidebar. Persisted across launches.
    private(set) var pinnedDomains: Set<String> = []

    /// Active filter applied to captured flows.
    var filter = FlowFilter() {
        didSet {
            guard filter != oldValue else { return }
            scheduleApplyFilter()
        }
    }
    /// Sidebar source currently selected, either live traffic or a saved call scope.
    var sourceSelection: SourceSelection = .all {
        didSet {
            guard sourceSelection != oldValue else { return }
            selectedSavedCallID = nil
            selectedSavedCall = nil
            filter.source = sourceSelection
        }
    }

    /// Writable projection of the Map Local master switch for `Toggle`.
    var mapLocalEnabledBinding: Bool {
        get { mapLocalEnabled }
        set { setMapLocalEnabled(newValue) }
    }

    /// Whether newly captured flows are recorded by the proxy.
    var isRecording = true
    /// Whether the root CA private key still needs keychain access before recording can start.
    var keychainAccessRequired = false
    /// Message explaining why keychain access is required.
    var keychainMessage: String?
    /// Whether the local proxy server is currently listening.
    var isProxyRunning = false
    /// Port the proxy listens on.
    var listenPort = 9090
    /// Last error reported while starting the proxy.
    var proxyError: String?
    /// Whether the port error alert is presented.
    var showPortError = false
    /// Whether the sidebar is visible.
    var showSidebar = true
    /// Arrangement of the flow list and inspector.
    var inspectorLayout: InspectorLayout = .horizontal
    /// Names of features that are configured and active.
    var activeTools: [String] = []

    /// Information about the current root certificate, when one exists.
    private(set) var certificateInfo: CertificateInfo?
    /// Trust state of the current root certificate.
    private(set) var certificateStatus: CertificateStatus = .notCreated
    /// Success message shown in the certificate settings.
    var certificateMessage: String?
    /// Error message shown in the certificate settings.
    var certificateError: String?
    /// Current SSL Proxying configuration.
    var sslProxyingConfiguration = SSLProxyingConfiguration()

    /// Whether the macOS system proxy points at this proxy.
    var isSystemProxyOn = false
    /// Last error reported by the system proxy controller.
    var systemProxyError: String?
    /// Success message shown in the system proxy settings.
    var systemProxyMessage: String?

    /// Simulator devices reported by `xcrun simctl`.
    var simulatorDevices: [SimulatorDevice] = []
    /// Identifiers of the Simulators selected for certificate installation.
    var selectedSimulatorIDs: Set<String> = []
    /// Per-device outcome of the last simulator operation.
    var simulatorResults: [String: SimulatorResult] = [:]
    /// Last error reported by the simulator service.
    var simulatorError: String?
    /// Success message shown in the Simulators settings.
    var simulatorMessage: String?
    /// Whether certificate installation on Simulators is in progress.
    var isPreparingSimulators = false
    /// Whether selected Simulators are being rebooted.
    var isRebootingSimulators = false
    /// Whether the `xcrun` command line tool is available.
    var xcrunAvailable = true

    /// Identifier of the flow the Edit and Repeat window should open for.
    var editRepeatRequestID: Int?

    /// Current Map Local rules.
    private(set) var mapLocalRules: [MapLocalRule] = []
    /// Whether Map Local is switched on.
    private(set) var mapLocalEnabled = true
    /// Default folder used for Map Local files.
    private(set) var mapLocalDefaultFolder: URL = RuleStore.defaultFolderURL
    /// Identifier of the Map Local rule selected in the rules window.
    var mapLocalSelectedRuleID: UUID?
    /// Incremented to ask the rules window to open or come to the front.
    var rulesWindowRequest = 0

    /// Saved API calls.
    private(set) var savedCalls: [SavedAPICall] = []
    /// Saved call currently shown in the inspector.
    private(set) var selectedSavedCall: SavedAPICall?
    /// Identifier of the selected saved call, which drives `selectedSavedCall`.
    var selectedSavedCallID: UUID? {
        didSet {
            guard selectedSavedCallID != oldValue else { return }
            selectedSavedCall = savedCalls.first { $0.id == selectedSavedCallID }
        }
    }
    /// Transient confirmation message shown after saving a call.
    var savedCallMessage: String?

    /// Controller that drives the flow table and applies incremental row updates.
    weak var tableController: FlowTableController?

    /// Running proxy server, or `nil` when it is stopped.
    private var proxy: ProxyServer?
    /// Task consuming flow store events while the app runs.
    private var eventTask: Task<Void, Never>?
    /// Whether a filter pass is already queued on the main queue.
    private var isApplyFilterScheduled = false
    /// Whether a selection refresh is already queued on the main queue.
    private var isSelectedFlowUpdateScheduled = false
    /// Task that clears `savedCallMessage` after a short delay.
    private var savedCallMessageTask: Task<Void, Never>?

    /// Creates the model with its backing services.
    /// - Parameters:
    ///   - store: Store that holds captured flows.
    ///   - certificateAuthority: Authority used to create and load the root certificate.
    ///   - trustManager: Manager used to install and trust the root certificate.
    ///   - sslProxying: Store for SSL Proxying rules.
    ///   - systemProxy: Controller for the macOS system proxy.
    ///   - simulatorService: Service that installs the root certificate on Simulators.
    ///   - ruleStore: Store for Map Local rules.
    ///   - savedCallStore: Store for saved API calls.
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
        pinnedDomains = Set(UserDefaults.standard.stringArray(forKey: Self.pinnedDomainsKey) ?? [])
    }

    /// Location of the persisted SSL Proxying configuration file.
    private var sslProxyingURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("TrafficLens", isDirectory: true)
            .appendingPathComponent("ssl-proxying.json")
    }

    /// Address the proxy listens on, in `host:port` form.
    var listenAddress: String {
        "127.0.0.1:\(listenPort)"
    }

    // MARK: - Lifecycle

    /// Loads persisted state, wires up store events, and starts the proxy.
    func start() async {
        await restoreSystemProxyIfNeeded()
        sslProxying.load(from: sslProxyingURL)
        sslProxyingConfiguration = sslProxying.configuration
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

    /// Starts a new proxy server on the given port, replacing any running instance.
    /// - Parameter port: Port to listen on; the bound port is stored back into `listenPort`.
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

    /// Stops the proxy and cancels background tasks, restoring the system proxy first.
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

    /// Toggles recording, prompting for keychain access first when it is required.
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

    /// Deletes every captured flow.
    func clearFlows() {
        store.clear()
    }

    /// Deletes the flows with the given identifiers.
    /// - Parameter ids: Identifiers of the flows to delete.
    func deleteFlows(ids: [Int]) {
        store.delete(ids: ids)
    }

    /// Pins or unpins a host and persists the pinned list.
    /// - Parameter host: Host to toggle; empty values are ignored.
    func toggleDomainPin(_ host: String) {
        guard !host.isEmpty else { return }
        if pinnedDomains.contains(host) {
            pinnedDomains.remove(host)
        } else {
            pinnedDomains.insert(host)
        }
        UserDefaults.standard.set(pinnedDomains.sorted(), forKey: Self.pinnedDomainsKey)
    }

    /// Reports whether a host is pinned.
    /// - Parameter host: Host to look up.
    /// - Returns: `true` when the host is pinned.
    func isDomainPinned(_ host: String) -> Bool {
        pinnedDomains.contains(host)
    }

    /// Looks up a captured flow by identifier.
    /// - Parameter id: Identifier of the flow.
    /// - Returns: The flow, or `nil` when it is not stored.
    func flow(id: Int) -> Flow? {
        guard let index = flowIndex[id] else { return nil }
        return flows[index]
    }

    /// Recomputes `visibleFlows` from the current filter and refreshes the table.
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
    // derived-state updates and run them after the current update pass.
    /// Coalesces filter changes and applies them after the current SwiftUI update pass.
    private func scheduleApplyFilter() {
        guard !isApplyFilterScheduled else { return }
        isApplyFilterScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isApplyFilterScheduled = false
            self.applyFilter()
        }
    }

    /// Coalesces selection changes and refreshes `selectedFlow` after the current update pass.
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

    /// Reloads certificate information and trust status.
    func refreshCertificateStatus() {
        certificateInfo = certificateAuthority.currentInfo() ?? certificateAuthority.loadExisting()
        certificateStatus = trustManager.status(for: certificateInfo)
    }

    /// Creates the root certificate when one does not exist yet.
    func createCertificateIfNeeded() {
        do {
            let info = try certificateAuthority.ensureCA()
            certificateInfo = info
            certificateStatus = trustManager.status(for: info)
        } catch {
            certificateError = error.localizedDescription
        }
    }

    /// Installs the root certificate and marks it as trusted.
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

    /// Adds the root certificate to the login keychain without changing trust settings.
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

    /// Removes trust for the root certificate and deletes the stored CA.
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

    /// Exports the root certificate with a save panel.
    /// - Parameter format: Encoding of the exported file.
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

    /// Stores and persists a new SSL Proxying configuration.
    /// - Parameter configuration: Configuration to sanitize, save, and apply.
    func updateSSLProxying(_ configuration: SSLProxyingConfiguration) {
        let sanitized = configuration.deduplicated()
        sslProxyingConfiguration = sanitized
        sslProxying.configuration = sanitized
        sslProxying.save(to: sslProxyingURL)
        updateActiveTools()
    }

    /// Reports whether SSL Proxying is enabled for a host.
    /// - Parameter host: Host to look up.
    /// - Returns: `true` when an enabled host rule matches.
    func isSSLProxyingEnabled(for host: String) -> Bool {
        let normalized = host.lowercased()
        return sslProxyingConfiguration.include.contains { rule in
            !rule.isApp && rule.isEnabled && rule.pattern.lowercased() == normalized
        }
    }

    /// Enables SSL Proxying for a host, adding a rule when none exists.
    /// - Parameter host: Host to decrypt.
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

    /// Toggles SSL Proxying for a host.
    /// - Parameter host: Host to enable or disable.
    func toggleSSLProxying(for host: String) {
        if isSSLProxyingEnabled(for: host) {
            disableSSLProxying(for: host)
        } else {
            enableSSLProxying(for: host)
        }
    }

    /// Removes SSL Proxying rules for a host.
    /// - Parameter host: Host to stop decrypting.
    func disableSSLProxying(for host: String) {
        var configuration = sslProxyingConfiguration
        let normalized = host.lowercased()
        configuration.include.removeAll { !$0.isApp && $0.pattern.lowercased() == normalized }
        updateSSLProxying(configuration)
    }

    /// Recomputes the names of features that are currently active.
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

    /// Toggles the macOS system proxy on or off.
    func toggleSystemProxy() async {
        if isSystemProxyOn {
            await disableSystemProxy()
        } else {
            await enableSystemProxy()
        }
    }

    /// Points the macOS system proxy at this proxy.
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

    /// Restores the macOS system proxy to its previous state.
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

    /// Restores a system proxy left behind by a previous launch.
    func restoreSystemProxyIfNeeded() async {
        do {
            try await systemProxy.restoreIfNeededOnLaunch()
        } catch {
            systemProxyError = (error as? SystemProxyError)?.errorDescription ?? error.localizedDescription
        }
        refreshSystemProxyState()
    }

    /// Refreshes `isSystemProxyOn` from the system proxy controller.
    func refreshSystemProxyState() {
        isSystemProxyOn = (try? systemProxy.isProxyActive(host: "127.0.0.1", port: listenPort)) ?? false
    }

    // MARK: - Simulators

    /// Reloads the Simulator device list and selects booted devices by default.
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

    /// Installs the root certificate on the selected Simulators, booting them when needed.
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
                    simulatorResults[device.udid] = .installed
                } catch {
                    simulatorResults[device.udid] = .failed((error as? SimulatorError)?.errorDescription ?? error.localizedDescription)
                }
            }
            simulatorMessage = "Certificate installed. Reboot the Simulators so they load it."
            await refreshSimulators()
        } catch {
            simulatorError = (error as? SimulatorError)?.errorDescription ?? error.localizedDescription
        }
    }

    /// Reboots the selected Simulators so they pick up the installed certificate.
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
                simulatorResults[device.udid] = .rebooted
            } catch {
                simulatorResults[device.udid] = .failed((error as? SimulatorError)?.errorDescription ?? error.localizedDescription)
            }
        }
        simulatorMessage = "Simulators rebooted."
        await refreshSimulators()
    }

    // MARK: - Edit and Repeat

    /// Requests the Edit and Repeat window to open for a flow.
    /// - Parameter flowID: Identifier of the flow to edit, or `nil` to do nothing.
    func requestEditRepeat(flowID: Int?) {
        guard let flowID else { return }
        editRepeatRequestID = flowID
    }

    /// Sends a draft request through the request sender.
    /// - Parameter draft: Request to send.
    /// - Returns: The resulting flow, or `nil` when sending fails.
    func sendDraft(_ draft: RequestDraft) async -> Flow? {
        do {
            return try await requestSender.send(draft)
        } catch {
            return nil
        }
    }

    /// Replays an existing flow with its captured request.
    /// - Parameter flow: Flow to repeat.
    func repeatFlow(_ flow: Flow) {
        let draft = RequestDraft.from(flow: flow)
        Task {
            _ = try? await requestSender.send(draft)
        }
    }

    // MARK: - Map Local

    /// Reloads Map Local rules and the master switch from the rule store.
    func refreshMapLocalRules() {
        mapLocalRules = ruleStore.rules
        mapLocalEnabled = ruleStore.isEnabled
        mapLocalDefaultFolder = ruleStore.defaultFolder
        updateActiveTools()
    }

    /// Switches Map Local on or off.
    /// - Parameter enabled: Whether Map Local should be active.
    func setMapLocalEnabled(_ enabled: Bool) {
        ruleStore.isEnabled = enabled
        refreshMapLocalRules()
    }

    @discardableResult
    /// Adds a Map Local rule and selects it.
    /// - Parameter rule: Rule to add.
    /// - Returns: `true` when the rule was added.
    func addMapLocalRule(_ rule: MapLocalRule) -> Bool {
        let added = ruleStore.add(rule)
        if added {
            mapLocalSelectedRuleID = rule.id
        }
        refreshMapLocalRules()
        return added
    }

    @discardableResult
    /// Replaces an existing Map Local rule.
    /// - Parameter rule: Updated rule.
    /// - Returns: `true` when the rule was found and updated.
    func updateMapLocalRule(_ rule: MapLocalRule) -> Bool {
        let updated = ruleStore.update(rule)
        refreshMapLocalRules()
        return updated
    }

    /// Deletes a Map Local rule and clears its selection.
    /// - Parameter id: Identifier of the rule to delete.
    func deleteMapLocalRule(id: UUID) {
        ruleStore.delete(id: id)
        if mapLocalSelectedRuleID == id {
            mapLocalSelectedRuleID = nil
        }
        refreshMapLocalRules()
    }

    /// Moves a Map Local rule within the list.
    /// - Parameters:
    ///   - from: Current index of the rule.
    ///   - to: Destination index of the rule.
    func moveMapLocalRule(from: Int, to: Int) {
        ruleStore.move(from: from, to: to)
        refreshMapLocalRules()
    }

    /// Enables or disables a Map Local rule.
    /// - Parameters:
    ///   - id: Identifier of the rule.
    ///   - isEnabled: Whether the rule should apply.
    func setMapLocalRuleEnabled(id: UUID, isEnabled: Bool) {
        ruleStore.setEnabled(id: id, isEnabled: isEnabled)
        refreshMapLocalRules()
    }

    /// Changes the default folder used for Map Local files.
    /// - Parameter url: New default folder.
    func setMapLocalDefaultFolder(_ url: URL) {
        ruleStore.defaultFolder = url
        refreshMapLocalRules()
    }

    /// Opens the default Map Local folder in Finder, creating it when missing.
    func revealMapLocalDefaultFolder() {
        let folder = ruleStore.ensureDefaultFolder()
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    /// Opens the rules window. When a flow is supplied (flow context menu),
    /// selects an existing rule for the same request or creates one pre-filled
    /// from the flow. Tools > Map Local… passes nil so opening the window never
    /// recreates a rule the user deleted.
    /// Opens the rules window. When a flow is supplied (flow context menu),
    /// selects an existing rule for the same request or creates one pre-filled
    /// from the flow. Tools > Map Local… passes nil so opening the window never
    /// recreates a rule the user deleted.
    /// - Parameter flowID: Identifier of the flow to base a new rule on, or `nil`.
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

    /// Builds a Map Local rule pre-filled from a captured flow.
    /// - Parameter flow: Flow to copy the response from.
    /// - Returns: A wildcard rule matching the flow's URL. Binary bodies are written
    ///   to the default folder and referenced by file path.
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
    /// Returns a warning when a rule matches HTTPS but SSL Proxying is not
    /// enabled for its host.
    /// - Parameter rule: Rule to check.
    /// - Returns: A warning message, or `nil` when the rule can apply.
    func mapLocalWarning(for rule: MapLocalRule) -> String? {
        guard rule.isHTTPS, let host = rule.host else { return nil }
        if sslProxying.shouldDecrypt(host: host, clientApp: "") {
            return nil
        }
        return "This rule matches HTTPS on \(host), but SSL Proxying is not enabled for that host. Enable SSL Proxying or the request will be tunnelled and the rule will not apply."
    }

    /// Derives a file extension from a content type.
    /// - Parameter contentType: MIME type of the body, or `nil`.
    /// - Returns: A preferred filename extension, or `bin` when none is known.
    private func fileExtension(for contentType: String?) -> String {
        guard let contentType else { return "bin" }
        let mime = contentType.split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces) } ?? contentType
        if let ext = UTType(mimeType: mime)?.preferredFilenameExtension, !ext.isEmpty {
            return ext
        }
        return "bin"
    }

    // MARK: - Saved API calls

    /// Saves a flow's request as a reusable API call.
    /// - Parameter flow: Flow whose request should be saved.
    func saveAPICall(flow: Flow) {
        guard let saved = savedCallStore.save(flow: flow) else {
            showSavedCallMessage("Could not save the request.")
            return
        }
        savedCalls = savedCallStore.calls
        showSavedCallMessage("Saved \(saved.name)")
    }

    /// Shows a transient confirmation message for two seconds.
    /// - Parameter message: Message to display.
    private func showSavedCallMessage(_ message: String) {
        savedCallMessage = message
        savedCallMessageTask?.cancel()
        savedCallMessageTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            self?.savedCallMessage = nil
        }
    }

    /// Deletes a saved API call and clears any selection pointing at it.
    /// - Parameter id: Identifier of the saved call.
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

    /// Reveals a saved call's file in Finder.
    /// - Parameter id: Identifier of the saved call.
    func revealSavedCallInFinder(id: UUID) {
        NSWorkspace.shared.activateFileViewerSelecting([savedCallStore.fileURL(for: id)])
    }

    // MARK: - Store events

    /// Applies a flow store event to the in-memory caches and the table.
    /// - Parameter event: Change emitted by the flow store.
    private func handle(_ event: FlowStore.Event) {
        switch event {
        case .upsert(let flow):
            if let index = flowIndex[flow.id] {
                let old = flows[index]
                flows[index] = flow
                if old.clientApp != flow.clientApp || old.host != flow.host {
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
            selectedFlowIDs.removeAll()
            selectedFlow = nil
            visibleCount = 0
            tableController?.apply(.clear)
            publishGroups()
        }
    }

    /// Rebuilds `flowIndex` entries from the given position to the end.
    /// - Parameter start: Index in `flows` where the rebuild begins.
    private func rebuildFlowIndex(from start: Int) {
        guard start < flows.count else { return }
        for index in start..<flows.count {
            flowIndex[flows[index].id] = index
        }
    }

    /// Rebuilds `visibleIndex` entries from the given position to the end.
    /// - Parameter start: Index in `visibleFlows` where the rebuild begins.
    private func rebuildVisibleIndex(from start: Int) {
        guard start < visibleFlows.count else { return }
        for index in start..<visibleFlows.count {
            visibleIndex[visibleFlows[index].id] = index
        }
    }

    /// Increments the sidebar group counts for a flow.
    /// - Parameter flow: Flow that was added.
    private func addToGroups(_ flow: Flow) {
        appCounts[flow.clientApp, default: 0] += 1
        let host = flow.host
        if !host.isEmpty {
            domainCounts[host, default: 0] += 1
        }
    }

    /// Decrements the sidebar group counts for a flow, removing empty groups.
    /// - Parameter flow: Flow that was removed.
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
    }

    /// Publishes sorted sidebar groups and the total flow count to observers.
    private func publishGroups() {
        appGroups = appCounts
            .map { SourceGroup(name: $0.key, count: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        domainGroups = domainCounts
            .map { SourceGroup(name: $0.key, count: $0.value) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        flowCount = flows.count
    }

    /// Resolves `selectedFlow` from the current selection.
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
