import Foundation

public enum SourceSelection: Hashable, Sendable {
    case all
    case pinned
    case savedAll
    case app(String)
    case domain(String)
}

public struct FlowFilter: Sendable, Equatable {
    public enum Field: String, CaseIterable, Sendable, Identifiable {
        case url
        case method
        case status
        case requestHeader
        case responseHeader
        case body

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .url: return "URL"
            case .method: return "Method"
            case .status: return "Status"
            case .requestHeader: return "Request Header"
            case .responseHeader: return "Response Header"
            case .body: return "Body"
            }
        }
    }

    public enum ContentKind: String, CaseIterable, Sendable, Identifiable {
        case all
        case http
        case https
        case json
        case image
        case other

        public var id: String { rawValue }

        public var title: String {
            switch self {
            case .all: return "All"
            case .http: return "HTTP"
            case .https: return "HTTPS"
            case .json: return "JSON"
            case .image: return "Image"
            case .other: return "Other"
            }
        }
    }

    public var text: String = ""
    public var field: Field = .url
    public var contentKind: ContentKind = .all
    public var source: SourceSelection = .all
    /// Hosts the user pinned from the sidebar. `.pinned` selects flows from these hosts.
    public var pinnedDomains: Set<String> = []

    public init(
        text: String = "",
        field: Field = .url,
        contentKind: ContentKind = .all,
        source: SourceSelection = .all,
        pinnedDomains: Set<String> = []
    ) {
        self.text = text
        self.field = field
        self.contentKind = contentKind
        self.source = source
        self.pinnedDomains = pinnedDomains
    }

    public var isEmpty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && contentKind == .all
            && source == .all
    }

    public func matches(_ flow: Flow) -> Bool {
        matchesSource(flow) && matchesKind(flow) && matchesText(flow)
    }

    private func matchesSource(_ flow: Flow) -> Bool {
        switch source {
        case .all:
            return true
        case .pinned:
            return pinnedDomains.contains(flow.host)
        case .savedAll:
            // Saved calls are snapshots shown separately from live flows.
            return false
        case .app(let name):
            return flow.clientApp == name
        case .domain(let host):
            return flow.host == host
        }
    }

    private func matchesKind(_ flow: Flow) -> Bool {
        switch contentKind {
        case .all:
            return true
        case .http:
            return flow.transport == .http
        case .https:
            return flow.transport != .http
        case .json:
            return flow.isJSON
        case .image:
            return flow.isImage
        case .other:
            return !flow.isJSON && !flow.isImage
        }
    }

    private func matchesText(_ flow: Flow) -> Bool {
        let needle = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        switch field {
        case .url:
            return flow.request.url.localizedCaseInsensitiveContains(needle)
        case .method:
            return flow.request.method.localizedCaseInsensitiveContains(needle)
        case .status:
            if let status = flow.response?.status {
                return String(status).contains(needle)
            }
            return flow.state.rawValue.localizedCaseInsensitiveContains(needle)
        case .requestHeader:
            return flow.request.headers.contains { $0.line.localizedCaseInsensitiveContains(needle) }
        case .responseHeader:
            return (flow.response?.headers ?? []).contains { $0.line.localizedCaseInsensitiveContains(needle) }
        case .body:
            if let text = flow.request.body?.lossyText(), text.localizedCaseInsensitiveContains(needle) {
                return true
            }
            if let text = flow.response?.body?.lossyText(), text.localizedCaseInsensitiveContains(needle) {
                return true
            }
            return false
        }
    }
}
