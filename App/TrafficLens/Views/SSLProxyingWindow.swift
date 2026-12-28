import SwiftUI
import ProxyCore

enum RuleTab: String, CaseIterable, Identifiable {
    case include
    case exclude

    var id: String { rawValue }
}

struct SSLProxyingWindow: View {
    @EnvironmentObject var model: AppModel
    @State private var configuration = SSLProxyingConfiguration()
    @State private var tab: RuleTab = .include
    @State private var loaded = false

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
                Text("Exclude wins over Include. Nothing is decrypted until an Include rule matches. Use * and ? as wildcards.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Add Rule") {
                    addRule()
                }
            }
            .padding(12)
        }
        .frame(minWidth: 580, minHeight: 460)
        .onAppear {
            configuration = model.sslProxyingConfiguration
            loaded = true
        }
        .onChange(of: configuration) { _, newValue in
            if loaded {
                model.updateSSLProxying(newValue)
            }
        }
    }

    private var rules: Binding<[SSLProxyingRule]> {
        tab == .include ? $configuration.include : $configuration.exclude
    }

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
                    Button {
                        removeRule(rule.id)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.borderless)
                    .help("Delete rule")
                }
            }
        }
        .listStyle(.plain)
    }

    private func addRule() {
        let rule = SSLProxyingRule(pattern: "")
        if tab == .include {
            configuration.include.append(rule)
        } else {
            configuration.exclude.append(rule)
        }
    }

    private func removeRule(_ id: UUID) {
        if tab == .include {
            configuration.include.removeAll { $0.id == id }
        } else {
            configuration.exclude.removeAll { $0.id == id }
        }
    }
}
