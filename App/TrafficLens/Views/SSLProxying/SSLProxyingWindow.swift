//
//  SSLProxyingWindow.swift
//  TrafficLens
//
//  Created by Asad Ali on 01/01/2027.
//

import SwiftUI
import ProxyCore

/// Window for editing the SSL proxying include and exclude rules.
struct SSLProxyingWindow: View {
    /// Shared app model providing the stored configuration.
    @Environment(AppModel.self) private var model
    /// Working copy of the SSL proxying configuration.
    @State private var configuration = SSLProxyingConfiguration()
    /// Rule list currently shown.
    @State private var tab: RuleTab = .include
    /// Whether the initial configuration has been loaded.
    @State private var loaded = false
    /// Warning shown when a duplicate or blank rule is rejected.
    @State private var duplicateMessage: String?

    /// The view's content.
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Toggle("Enable SSL Proxying", isOn: $configuration.isEnabled)
                Spacer()
            }
            .padding(12)
            Divider()
            Picker("", selection: $tab) {
                Text("Include").tag(RuleTab.include)
                Text("Exclude").tag(RuleTab.exclude)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(12)
            Divider()
            rulesList
            Divider()
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Exclude wins over Include. Nothing is decrypted until an Include rule matches. Use * and ? as wildcards.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if let duplicateMessage {
                        Label(duplicateMessage, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                Spacer()
                Button("Add Rule") {
                    addRule()
                }
            }
            .padding(12)
        }
        .frame(minWidth: 580, minHeight: 460)
        .onAppear {
            configuration = model.sslProxyingConfiguration.deduplicated()
            loaded = true
        }
        .onChange(of: configuration) { oldValue, newValue in
            guard loaded else { return }
            let sanitized = newValue.deduplicated()
            if sanitized != newValue {
                configuration = sanitized
                duplicateMessage = "Duplicate entries are not allowed. The duplicate was removed."
                model.updateSSLProxying(sanitized)
                return
            }
            if oldValue != newValue && oldValue.deduplicated() == newValue {
                // Re-entrant call from assigning the sanitized value above.
                return
            }
            duplicateMessage = nil
            model.updateSSLProxying(sanitized)
        }
    }

    /// Binding to the rule list for the selected tab.
    private var rules: Binding<[SSLProxyingRule]> {
        tab == .include ? $configuration.include : $configuration.exclude
    }

    /// Editable list of rules for the selected tab.
    private var rulesList: some View {
        List {
            ForEach(rules) { $rule in
                HStack(spacing: 8) {
                    Toggle("", isOn: $rule.isEnabled)
                        .labelsHidden()
                    Picker("", selection: $rule.isApp) {
                        Text("Domain").tag(false)
                        Text("App").tag(true)
                    }
                    .labelsHidden()
                    .frame(width: 90)
                    TextField(
                        tab == .include ? "example.com or *.example.com" : "excluded.example.com",
                        text: $rule.pattern
                    )
                    .textFieldStyle(.roundedBorder)
                    Button("Delete Rule", systemImage: "trash") {
                        removeRule(rule.id)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Delete rule")
                }
            }
        }
        .listStyle(.plain)
    }

    /// Appends a blank rule to the selected tab, unless one already exists.
    private func addRule() {
        let list = tab == .include ? configuration.include : configuration.exclude
        if list.contains(where: { $0.normalizedPattern.isEmpty }) {
            duplicateMessage = "A blank rule already exists. Enter a domain or app name before adding another."
            return
        }
        let rule = SSLProxyingRule(pattern: "")
        if tab == .include {
            configuration.include.append(rule)
        } else {
            configuration.exclude.append(rule)
        }
        duplicateMessage = nil
    }

    /// Removes the rule with the given identifier from the selected tab.
    /// - Parameter id: Identifier of the rule to remove.
    private func removeRule(_ id: UUID) {
        if tab == .include {
            configuration.include.removeAll { $0.id == id }
        } else {
            configuration.exclude.removeAll { $0.id == id }
        }
        duplicateMessage = nil
    }
}
