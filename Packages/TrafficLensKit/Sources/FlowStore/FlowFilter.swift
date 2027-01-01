//
//  FlowFilter.swift
//  FlowStore
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation

/// Sidebar selection that scopes the flow list to a source.
public enum SourceSelection: Hashable, Sendable {
    /// Match every source, live and saved.
    case all
    /// Match only saved API calls.
    case savedAll
    /// Match flows sent by the named app.
    case app(String)
    /// Match flows sent to the given host.
    case domain(String)
}

/// Criteria that decide which captured flows are visible in the flow list.
public struct FlowFilter: Sendable, Equatable {
    /// Flow field searched by the filter's text query.
    public enum Field: String, CaseIterable, Sendable, Identifiable {
        /// Search the request URL.
        case url
        /// Search the request method.
        case method
        /// Search the response status or flow state.
        case status
        /// Search request header lines.
        case requestHeader
        /// Search response header lines.
        case responseHeader
        /// Search request and response bodies.
        case body

        /// Stable identifier equal to the case's raw value.
        public var id: String { rawValue }

        /// Display title for the field.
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

    /// Content type category used by the filter's content chips.
    public enum ContentKind: String, CaseIterable, Sendable, Identifiable {
        /// Match any content type.
        case all
        /// Match plain HTTP flows.
        case http
        /// Match encrypted HTTPS flows.
        case https
        /// Match JSON content.
        case json
        /// Match image content.
        case image
        /// Match content that is neither JSON nor an image.
        case other

        /// Stable identifier equal to the case's raw value.
        public var id: String { rawValue }

        /// Display title for the content kind.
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

    /// Search text matched against the selected field.
    public var text: String = ""
    /// Field the search text is matched against.
    public var field: Field = .url
    /// Content kind restriction.
    public var contentKind: ContentKind = .all
    /// Source restriction.
    public var source: SourceSelection = .all

    /// Creates a filter.
    /// - Parameters:
    ///   - text: Search text.
    ///   - field: Field the search text is matched against.
    ///   - contentKind: Content kind restriction.
    ///   - source: Source restriction.
    public init(text: String = "", field: Field = .url, contentKind: ContentKind = .all, source: SourceSelection = .all) {
        self.text = text
        self.field = field
        self.contentKind = contentKind
        self.source = source
    }

    /// Whether the filter applies no restrictions.
    public var isEmpty: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && contentKind == .all
            && source == .all
    }

    /// Whether the flow satisfies the source, content kind, and text conditions.
    /// - Parameter flow: The flow to test.
    /// - Returns: `true` when the flow passes all three checks.
    public func matches(_ flow: Flow) -> Bool {
        matchesSource(flow) && matchesKind(flow) && matchesText(flow)
    }

    /// Whether the flow matches the selected source. Saved calls are never matched here; they are shown separately.
    private func matchesSource(_ flow: Flow) -> Bool {
        switch source {
        case .all:
            return true
        case .savedAll:
            // Saved calls are snapshots shown separately from live flows.
            return false
        case .app(let name):
            return flow.clientApp == name
        case .domain(let host):
            return flow.host == host
        }
    }

    /// Whether the flow matches the selected content kind.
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

    /// Whether the search text matches the selected field of the flow.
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
