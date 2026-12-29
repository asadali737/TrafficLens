import SwiftUI
import FlowStore

enum RequestTab: String, CaseIterable, Identifiable {
    case header
    case query
    case cookies
    case auth
    case body
    case raw
    case summary

    var id: String { rawValue }

    var title: String {
        switch self {
        case .header: return "Header"
        case .query: return "Query"
        case .cookies: return "Cookies"
        case .auth: return "Auth"
        case .body: return "Body"
        case .raw: return "Raw"
        case .summary: return "Summary"
        }
    }
}

enum ResponseTab: String, CaseIterable, Identifiable {
    case header
    case setCookie
    case body
    case raw

    var id: String { rawValue }

    var title: String {
        switch self {
        case .header: return "Header"
        case .setCookie: return "Set-Cookie"
        case .body: return "Body"
        case .raw: return "Raw"
        }
    }
}

struct InspectorView: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        Group {
            if let saved = model.selectedSavedCall {
                VStack(spacing: 0) {
                    HStack(spacing: 8) {
                        Label("Saved \(saved.savedAt.formatted(date: .abbreviated, time: .shortened))", systemImage: "square.and.arrow.down")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("Reveal in Finder") {
                            model.revealSavedCallInFinder(id: saved.id)
                        }
                        .controlSize(.small)
                        Button("Delete", role: .destructive) {
                            model.deleteSavedCall(id: saved.id)
                        }
                        .controlSize(.small)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    Divider()
                    FlowInspector(flow: saved.flow)
                }
            } else if model.sourceSelection == .savedAll {
                ContentUnavailableView(
                    "No Saved API Selected",
                    systemImage: "square.and.arrow.down",
                    description: Text("Select a saved API call to inspect its request and response.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let flow = model.selectedFlow {
                FlowInspector(flow: flow)
            } else {
                ContentUnavailableView(
                    "No Flow Selected",
                    systemImage: "rectangle.dashed",
                    description: Text("Select a flow to inspect its request and response.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct FlowInspector: View {
    let flow: Flow
    @EnvironmentObject var model: AppModel
    @State private var requestTab: RequestTab = .header
    @State private var responseTab: ResponseTab = .header

    var body: some View {
        VStack(spacing: 0) {
            FlowHeaderView(flow: flow)
            Divider()
            if model.inspectorLayout == .horizontal {
                HSplitView {
                    RequestPane(flow: flow, tab: $requestTab)
                        .frame(minWidth: 240, maxHeight: .infinity)
                    ResponsePane(flow: flow, tab: $responseTab)
                        .frame(minWidth: 240, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VSplitView {
                    RequestPane(flow: flow, tab: $requestTab)
                        .frame(minHeight: 80, maxHeight: .infinity)
                    ResponsePane(flow: flow, tab: $responseTab)
                        .frame(minHeight: 80, maxHeight: .infinity)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct FlowHeaderView: View {
    let flow: Flow

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .top, spacing: 8) {
                Text(flow.request.method)
                    .font(.system(.caption, design: .monospaced, weight: .semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.15))
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                Text(flow.request.url)
                    .font(.system(.caption, design: .monospaced))
                    .lineLimit(2)
                    .textSelection(.enabled)
                Spacer(minLength: 0)
            }
            HStack(spacing: 10) {
                if let response = flow.response {
                    Text("\(response.status) \(response.reason)")
                        .font(.caption)
                        .foregroundStyle(response.status >= 400 ? .red : .primary)
                } else {
                    Text(Formatters.stateTitle(flow.state))
                        .font(.caption)
                        .foregroundStyle(flow.state == .failed ? .red : .secondary)
                }
                if let duration = flow.timing.duration {
                    Text(Formatters.duration(duration))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(flow.clientApp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if flow.transport != .http {
                    Text(Formatters.transportTitle(flow.transport))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                if let rule = flow.appliedRule {
                    Text("Rule: \(rule)")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if flow.isResent {
                    Text("Resent")
                        .font(.caption)
                        .foregroundStyle(.purple)
                }
                Spacer(minLength: 0)
            }
            if let error = flow.error {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .textSelection(.enabled)
            }
        }
        .padding(8)
    }
}

struct RequestPane: View {
    let flow: Flow
    @Binding var tab: RequestTab

    var body: some View {
        VStack(spacing: 0) {
            TabBar(items: RequestTab.allCases, selection: $tab)
            Divider()
            switch tab {
            case .header:
                HeaderListView(headers: flow.request.headers)
            case .query:
                QueryListView(items: flow.request.queryItems)
            case .cookies:
                CookieListView(cookies: flow.request.cookies)
            case .auth:
                AuthView(headers: flow.request.headers)
            case .body:
                BodyViewer(
                    storage: flow.request.body,
                    contentType: flow.request.header("Content-Type"),
                    contentEncoding: flow.request.header("Content-Encoding")
                )
            case .raw:
                TextViewRepresentable(text: RawMessage.request(flow))
            case .summary:
                SummaryView(flow: flow)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct ResponsePane: View {
    let flow: Flow
    @Binding var tab: ResponseTab

    var body: some View {
        VStack(spacing: 0) {
            TabBar(items: ResponseTab.allCases, selection: $tab)
            Divider()
            if let response = flow.response {
                switch tab {
                case .header:
                    HeaderListView(headers: response.headers)
                case .setCookie:
                    CookieListView(cookies: response.cookies)
                case .body:
                    BodyViewer(
                        storage: response.body,
                        contentType: response.header("Content-Type"),
                        contentEncoding: response.header("Content-Encoding")
                    )
                case .raw:
                    TextViewRepresentable(text: RawMessage.response(flow))
                }
            } else if let error = flow.error {
                ContentUnavailableView(
                    "Request Failed",
                    systemImage: "exclamationmark.triangle",
                    description: Text(error)
                )
            } else {
                ProgressView("Waiting for response…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct TabBar<Tab: Hashable & Identifiable>: View where Tab: RawRepresentable, Tab.RawValue == String {
    let items: [Tab]
    @Binding var selection: Tab

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                ForEach(items) { item in
                    Button {
                        selection = item
                    } label: {
                        Text(title(for: item))
                            .font(.caption)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(selection == item ? Color.accentColor.opacity(0.2) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 4))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
        }
    }

    private func title(for item: Tab) -> String {
        if let requestTab = item as? RequestTab {
            return requestTab.title
        }
        if let responseTab = item as? ResponseTab {
            return responseTab.title
        }
        return item.rawValue
    }
}

struct HeaderListView: View {
    let headers: [HeaderField]

    var body: some View {
        if headers.isEmpty {
            ContentUnavailableView("No Headers", systemImage: "list.bullet")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(headers.enumerated()), id: \.offset) { _, header in
                        HStack(alignment: .top, spacing: 8) {
                            Text(header.name)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 130, alignment: .leading)
                            Text(header.value)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

struct QueryListView: View {
    let items: [QueryItem]

    var body: some View {
        if items.isEmpty {
            ContentUnavailableView("No Query Items", systemImage: "questionmark.circle")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                        HStack(alignment: .top, spacing: 8) {
                            Text(item.name)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .frame(width: 130, alignment: .leading)
                            Text(item.value)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

struct CookieListView: View {
    let cookies: [Cookie]

    var body: some View {
        if cookies.isEmpty {
            ContentUnavailableView("No Cookies", systemImage: "circle.dashed")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(cookies.enumerated()), id: \.offset) { _, cookie in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(alignment: .top, spacing: 8) {
                                Text(cookie.name)
                                    .font(.system(.caption, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 130, alignment: .leading)
                                Text(cookie.value)
                                    .font(.system(.caption, design: .monospaced))
                                    .textSelection(.enabled)
                                Spacer(minLength: 0)
                            }
                            if !cookie.attributes.isEmpty {
                                HStack(alignment: .top, spacing: 8) {
                                    Spacer().frame(width: 130)
                                    Text(cookie.attributes.keys.sorted().map { key in
                                        let value = cookie.attributes[key] ?? ""
                                        return value.isEmpty ? key : "\(key)=\(value)"
                                    }.joined(separator: "; "))
                                        .font(.system(.caption2, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .textSelection(.enabled)
                                    Spacer(minLength: 0)
                                }
                            }
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

struct AuthView: View {
    let headers: [HeaderField]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                if let auth = headers.first(where: { $0.name.caseInsensitiveCompare("Authorization") == .orderedSame })?.value {
                    let parts = auth.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
                    let scheme = String(parts.first ?? "")
                    let credentials = parts.count > 1 ? String(parts[1]) : ""
                    row("Scheme", scheme)
                    row("Credentials", credentials)
                    if scheme.lowercased() == "basic",
                       let data = Data(base64Encoded: credentials),
                       let decoded = String(data: data, encoding: .utf8) {
                        row("Decoded", decoded)
                    }
                } else {
                    Text("No Authorization header.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 90, alignment: .leading)
            Text(value)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
}

struct SummaryView: View {
    let flow: Flow

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                section("General") {
                    row("ID", "\(flow.id)")
                    row("Client", flow.clientApp)
                    row("State", Formatters.stateTitle(flow.state))
                    row("Transport", Formatters.transportTitle(flow.transport))
                    if let error = flow.error {
                        row("Error", error)
                    }
                    if let rule = flow.appliedRule {
                        row("Rule", rule)
                    }
                    if let original = flow.originalFlowID {
                        row("Original", "#\(original)")
                    }
                }
                section("Timing") {
                    row("Start", Formatters.dateTime(flow.timing.start))
                    row("DNS", Formatters.duration(flow.timing.dns))
                    row("Connect", Formatters.duration(flow.timing.connect))
                    row("TLS", Formatters.duration(flow.timing.tls))
                    row("First Byte", Formatters.duration(flow.timing.firstByte))
                    row("End", flow.timing.end.map(Formatters.dateTime) ?? "—")
                    row("Duration", Formatters.duration(flow.timing.duration))
                }
                section("Size") {
                    row("Bytes Sent", Formatters.bytes(flow.bytesSent))
                    row("Bytes Received", Formatters.bytes(flow.bytesReceived))
                    row("Request Body", Formatters.bytes(flow.request.bodySize))
                    row("Response Body", Formatters.bytes(flow.response?.bodySize ?? 0))
                }
                section("Connection") {
                    row("Host", flow.connection.remoteHost ?? "—")
                    row("IP", flow.connection.remoteIP ?? "—")
                    row("Port", flow.connection.remotePort.map(String.init) ?? "—")
                    row("TLS", flow.connection.tlsVersion ?? "—")
                    row("Cipher", flow.connection.cipherSuite ?? "—")
                    row("Certificate", flow.connection.certificateSubject ?? "—")
                    row("Expires", flow.connection.certificateExpiry.map(Formatters.dateTime) ?? "—")
                }
            }
            .padding(8)
        }
    }

    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(width: 100, alignment: .leading)
            Text(value)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
            Spacer(minLength: 0)
        }
    }
}
