//
//  MapLocalResponder.swift
//  RuleEngine
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import FlowStore
import UniformTypeIdentifiers

/// Turns a matching Map Local rule into the response the proxy sends instead of
/// contacting the server. Files are read at request time so edits apply without
/// re-saving the rule.
public struct MapLocalResponder: Sendable {
    /// Creates a responder.
    public init() {}

    /// Produces the response for a matching rule.
    /// - Parameters:
    ///   - rule: The rule that matched the request.
    ///   - request: The request being answered.
    /// - Returns: The response to send, or a failure response describing why the
    ///   rule could not serve one.
    public func respond(rule: MapLocalRule, request: RecordedRequest) -> MapLocalOverride {
        let delay = max(0, rule.delayMilliseconds)
        switch rule.source {
        case .message:
            return respondMessage(rule: rule, delay: delay)
        case .file:
            return respondFile(rule: rule, delay: delay)
        case .directory:
            return respondDirectory(rule: rule, request: request, delay: delay)
        }
    }

    // MARK: - Sources

    /// Serves the edited HTTP message, or the file it points at when the body
    /// contains a `<FILE_URL="...">` line.
    /// - Parameters:
    ///   - rule: The rule that matched the request.
    ///   - delay: Delay in milliseconds to attach to the response.
    /// - Returns: The response to send.
    private func respondMessage(rule: MapLocalRule, delay: Int) -> MapLocalOverride {
        if let path = MapLocalMessageCodec.fileURL(in: rule.body) {
            return loadFile(at: path, rule: rule, delay: delay)
        }
        let data = Data(rule.body.utf8)
        let contentType: String
        if JSONBodyValidator.looksLikeJSON(rule.body) && JSONBodyValidator.validate(rule.body) == nil {
            contentType = "application/json"
        } else {
            contentType = "text/plain; charset=utf-8"
        }
        return success(rule: rule, body: data, contentType: contentType, delay: delay)
    }

    /// Serves the file selected by the rule.
    /// - Parameters:
    ///   - rule: The rule that matched the request.
    ///   - delay: Delay in milliseconds to attach to the response.
    /// - Returns: The response to send, or a failure response when no file is set.
    private func respondFile(rule: MapLocalRule, delay: Int) -> MapLocalOverride {
        guard let rawPath = rule.filePath?.trimmingCharacters(in: .whitespacesAndNewlines), !rawPath.isEmpty else {
            return failure(
                rule: rule,
                status: 502,
                message: "Map Local rule \"\(rule.name)\" has no local file selected.",
                delay: delay
            )
        }
        return loadFile(at: rawPath, rule: rule, delay: delay)
    }

    /// Maps the request path into the rule's folder and serves the matching file,
    /// falling back to `index.html` for directory paths.
    /// - Parameters:
    ///   - rule: The rule that matched the request.
    ///   - request: The request being answered.
    ///   - delay: Delay in milliseconds to attach to the response.
    /// - Returns: The response to send, or a failure response when the folder is
    ///   missing or the path escapes it.
    private func respondDirectory(rule: MapLocalRule, request: RecordedRequest, delay: Int) -> MapLocalOverride {
        guard let rawFolder = rule.directoryPath?.trimmingCharacters(in: .whitespacesAndNewlines), !rawFolder.isEmpty else {
            return failure(
                rule: rule,
                status: 502,
                message: "Map Local rule \"\(rule.name)\" has no local folder selected.",
                delay: delay
            )
        }
        let folder = URL(fileURLWithPath: (rawFolder as NSString).expandingTildeInPath, isDirectory: true)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return failure(
                rule: rule,
                status: 502,
                message: "Map Local could not find the folder for rule \"\(rule.name)\".\n\n\(folder.path)",
                delay: delay
            )
        }
        guard let relative = relativePath(rule: rule, request: request) else {
            return failure(
                rule: rule,
                status: 502,
                message: "Map Local could not map the request path for rule \"\(rule.name)\".",
                delay: delay
            )
        }
        guard let fileURL = safeFileURL(folder: folder, relativePath: relative) else {
            return failure(
                rule: rule,
                status: 403,
                message: "Map Local blocked a path that escapes the mapped folder for rule \"\(rule.name)\".\n\n\(relative)",
                delay: delay
            )
        }
        var target = fileURL
        var targetIsDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: target.path, isDirectory: &targetIsDirectory), targetIsDirectory.boolValue {
            target = target.appendingPathComponent("index.html")
        }
        return loadFile(at: target.path, rule: rule, delay: delay)
    }

    // MARK: - File loading

    /// Reads a file from disk and builds a response from its bytes.
    /// - Parameters:
    ///   - rawPath: Path to the file, which may start with `~`.
    ///   - rule: The rule that matched the request.
    ///   - delay: Delay in milliseconds to attach to the response.
    /// - Returns: The response to send, or a failure response when the file is
    ///   missing, is a folder or cannot be read.
    private func loadFile(at rawPath: String, rule: MapLocalRule, delay: Int) -> MapLocalOverride {
        let expanded = (rawPath as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: expanded)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) else {
            return failure(
                rule: rule,
                status: 502,
                message: "Map Local could not find the file for rule \"\(rule.name)\".\n\n\(url.path)",
                delay: delay
            )
        }
        if isDirectory.boolValue {
            return failure(
                rule: rule,
                status: 502,
                message: "Map Local expected a file but found a folder for rule \"\(rule.name)\".\n\n\(url.path)",
                delay: delay
            )
        }
        do {
            let data = try Data(contentsOf: url)
            return success(rule: rule, body: data, contentType: mimeType(for: url), delay: delay)
        } catch {
            return failure(
                rule: rule,
                status: 502,
                message: "Map Local could not read the file for rule \"\(rule.name)\".\n\n\(url.path)\n\n\(error.localizedDescription)",
                delay: delay
            )
        }
    }

    // MARK: - Directory mapping

    /// Strips the rule's directory prefix from the request path.
    /// - Parameters:
    ///   - rule: The rule that matched the request.
    ///   - request: The request being answered.
    /// - Returns: The path relative to the mapped folder, or `nil` when the
    ///   request path does not start with the prefix.
    private func relativePath(rule: MapLocalRule, request: RecordedRequest) -> String? {
        guard let components = URLComponents(string: request.url) else { return nil }
        let requestPath = components.path
        let prefixPath: String
        if let prefixComponents = URLComponents(string: rule.directoryPrefix) {
            prefixPath = prefixComponents.path
        } else {
            prefixPath = rule.directoryPrefix
        }
        guard requestPath.hasPrefix(prefixPath) else { return nil }
        var relative = String(requestPath.dropFirst(prefixPath.count))
        if relative.isEmpty || relative.hasSuffix("/") {
            relative += "index.html"
        }
        return relative
    }

    /// Resolves a relative path inside the folder and rejects anything that
    /// escapes it, including `..` segments and symlinks pointing outside.
    /// - Parameters:
    ///   - folder: The mapped folder.
    ///   - relativePath: The percent-encoded path relative to the folder.
    /// - Returns: The resolved file URL, or `nil` when the path escapes the folder.
    private func safeFileURL(folder: URL, relativePath: String) -> URL? {
        let decoded = relativePath.removingPercentEncoding ?? relativePath
        if decoded.hasPrefix("/") || decoded.contains("\0") { return nil }
        let parts = decoded.split(separator: "/", omittingEmptySubsequences: false)
        if parts.contains("..") { return nil }
        let folderStandardized = folder.standardizedFileURL
        let candidate = folderStandardized.appendingPathComponent(decoded).standardizedFileURL
        let folderResolved = folderStandardized.resolvingSymlinksInPath()
        let candidateResolved = candidate.resolvingSymlinksInPath()
        let folderPath = folderResolved.path.hasSuffix("/") ? folderResolved.path : folderResolved.path + "/"
        guard candidateResolved.path.hasPrefix(folderPath) else { return nil }
        return candidateResolved
    }

    // MARK: - Response building

    /// Builds a successful response from the rule's status and headers.
    /// - Parameters:
    ///   - rule: The rule that matched the request.
    ///   - body: Response body bytes.
    ///   - contentType: Content type to add when the rule does not set one.
    ///   - delay: Delay in milliseconds to attach to the response.
    /// - Returns: The response to send.
    private func success(rule: MapLocalRule, body: Data, contentType: String?, delay: Int) -> MapLocalOverride {
        let status = min(max(rule.status, 100), 599)
        let headers = finalHeaders(ruleHeaders: rule.headers, body: body, contentType: contentType)
        return MapLocalOverride(
            ruleName: rule.name,
            status: status,
            reason: HTTPReasonPhrase.reason(for: status),
            headers: headers,
            body: body,
            delayMilliseconds: delay,
            errorMessage: nil
        )
    }

    /// Builds a plain-text failure response that also flags the flow as failed.
    /// - Parameters:
    ///   - rule: The rule that matched the request.
    ///   - status: HTTP status code to return.
    ///   - message: Failure description, sent as the response body.
    ///   - delay: Delay in milliseconds to attach to the response.
    /// - Returns: The failure response to send.
    private func failure(rule: MapLocalRule, status: Int, message: String, delay: Int) -> MapLocalOverride {
        let body = Data((message + "\n").utf8)
        let headers = finalHeaders(ruleHeaders: [], body: body, contentType: "text/plain; charset=utf-8")
        return MapLocalOverride(
            ruleName: rule.name,
            status: status,
            reason: HTTPReasonPhrase.reason(for: status),
            headers: headers,
            body: body,
            delayMilliseconds: delay,
            errorMessage: message
        )
    }

    /// Recalculates Content-Length from the served bytes and removes encoding
    /// headers that would conflict with the local body.
    /// - Parameters:
    ///   - ruleHeaders: Headers configured on the rule.
    ///   - body: Response body bytes used to compute `Content-Length`.
    ///   - contentType: Content type to add when the rule does not set one.
    /// - Returns: The headers to send.
    private func finalHeaders(ruleHeaders: [HeaderField], body: Data, contentType: String?) -> [HeaderField] {
        let blocked: Set<String> = ["content-length", "transfer-encoding", "content-encoding"]
        var headers = ruleHeaders.filter { !blocked.contains($0.name.lowercased()) }
        if !headers.contains(where: { $0.name.caseInsensitiveCompare("Content-Type") == .orderedSame }),
           let contentType {
            headers.append(HeaderField(name: "Content-Type", value: contentType))
        }
        headers.append(HeaderField(name: "Content-Length", value: String(body.count)))
        return headers
    }

    /// Guesses the MIME type from the file extension.
    /// - Parameter url: The file whose type is needed.
    /// - Returns: The preferred MIME type, or `application/octet-stream` when unknown.
    private func mimeType(for url: URL) -> String {
        let ext = url.pathExtension
        if !ext.isEmpty, let type = UTType(filenameExtension: ext), let mime = type.preferredMIMEType {
            return mime
        }
        return "application/octet-stream"
    }
}

/// Reason phrases for the status codes a Map Local rule can produce.
public enum HTTPReasonPhrase {
    /// Reason phrases keyed by status code.
    private static let phrases: [Int: String] = [
        100: "Continue",
        101: "Switching Protocols",
        200: "OK",
        201: "Created",
        202: "Accepted",
        203: "Non-Authoritative Information",
        204: "No Content",
        205: "Reset Content",
        206: "Partial Content",
        300: "Multiple Choices",
        301: "Moved Permanently",
        302: "Found",
        303: "See Other",
        304: "Not Modified",
        307: "Temporary Redirect",
        308: "Permanent Redirect",
        400: "Bad Request",
        401: "Unauthorized",
        402: "Payment Required",
        403: "Forbidden",
        404: "Not Found",
        405: "Method Not Allowed",
        406: "Not Acceptable",
        408: "Request Timeout",
        409: "Conflict",
        410: "Gone",
        411: "Length Required",
        412: "Precondition Failed",
        413: "Payload Too Large",
        415: "Unsupported Media Type",
        418: "I'm a teapot",
        422: "Unprocessable Entity",
        429: "Too Many Requests",
        500: "Internal Server Error",
        501: "Not Implemented",
        502: "Bad Gateway",
        503: "Service Unavailable",
        504: "Gateway Timeout"
    ]

    /// Returns the reason phrase for a status code.
    /// - Parameter status: The HTTP status code.
    /// - Returns: The standard reason phrase, or an empty string when unknown.
    public static func reason(for status: Int) -> String {
        phrases[status] ?? ""
    }
}
