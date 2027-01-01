//
//  TrustManager.swift
//  CertificateKit
//
//  Created by Asad Ali on 01/01/2027.
//

import Foundation
import Security

/// Reads and changes macOS trust settings for the TrafficLens root CA.
public final class TrustManager: @unchecked Sendable {
    /// Process-wide shared trust manager.
    public static let shared = TrustManager()

    /// Creates a trust manager.
    public init() {}

    /// Determines the installation and trust state of a root CA.
    /// - Parameter info: Certificate metadata, or `nil` when no CA exists.
    /// - Returns: The current status of the certificate.
    public func status(for info: CertificateInfo?) -> CertificateStatus {
        guard let info else { return .notCreated }
        if info.isExpired { return .expired }
        guard let certificate = SecCertificateCreateWithData(nil, info.derBytes as CFData) else {
            return .notTrusted
        }
        return isTrusted(certificate) ? .trusted : .notTrusted
    }

    /// Checks the user, admin and system trust domains for a trust-root setting.
    public func isTrusted(_ certificate: SecCertificate) -> Bool {
        let domains: [SecTrustSettingsDomain] = [.user, .admin, .system]
        for domain in domains {
            var settings: CFArray?
            let status = SecTrustSettingsCopyTrustSettings(certificate, domain, &settings)
            guard status == errSecSuccess, let array = settings as? [[String: Any]] else {
                continue
            }
            for entry in array {
                if let result = entry[kSecTrustSettingsResult as String] as? Int,
                   result == Int(SecTrustSettingsResult.trustRoot.rawValue)
                    || result == Int(SecTrustSettingsResult.trustAsRoot.rawValue) {
                    return true
                }
            }
        }
        return false
    }

    /// Adds the certificate to the System keychain as a trusted root. macOS shows
    /// the administrator prompt. A cancelled prompt throws `.userCancelled` and
    /// changes nothing.
    @discardableResult
    public func installAndTrust(pem: String) async throws -> CertificateStatus {
        let url = try writeTemporaryPEM(pem)
        defer { try? FileManager.default.removeItem(at: url) }
        let command = "/usr/bin/security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain "
        try await runWithAdministratorPrivileges(command: command, path: url.path)
        return status(for: CertificateAuthority.shared.currentInfo())
    }

    /// Adds the certificate to the login keychain without trusting it. The
    /// certificate is already stored there by `CertificateAuthority`; this
    /// re-adds it if needed.
    public func addToLoginKeychain(pem: String) async throws {
        let url = try writeTemporaryPEM(pem)
        defer { try? FileManager.default.removeItem(at: url) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        process.arguments = ["add-certificates", "-k", loginKeychainPath(), url.path]
        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let message = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw CertificateKitError.trustCommandFailed(message.isEmpty ? "security add-certificates failed" : message)
        }
    }

    /// Removes trust settings for the certificate. Errors for certificates that
    /// were never trusted are ignored.
    public func removeTrust(pem: String) async throws {
        let url = try writeTemporaryPEM(pem)
        defer { try? FileManager.default.removeItem(at: url) }
        if let certificate = SecCertificateCreateWithData(nil, Data(pem.utf8) as CFData) {
            SecTrustSettingsRemoveTrustSettings(certificate, .user)
        }
        let command = "/usr/bin/security remove-trusted-cert -d "
        do {
            try await runWithAdministratorPrivileges(command: command, path: url.path)
        } catch CertificateKitError.userCancelled {
            throw CertificateKitError.userCancelled
        } catch {
            // The certificate may not have been trusted; that is fine for reset.
        }
    }

    // MARK: - Helpers

    /// Writes a PEM certificate to a uniquely named temporary file.
    /// - Parameter pem: PEM-encoded certificate text.
    /// - Returns: URL of the written file.
    /// - Throws: An error when the file cannot be created or written.
    private func writeTemporaryPEM(_ pem: String) throws -> URL {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("TrafficLens", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("trafficlens-ca-\(UUID().uuidString).pem")
        try pem.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    /// Returns the path of the current user's login keychain file.
    /// - Returns: Absolute path to `login.keychain-db`.
    private func loginKeychainPath() -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return "\(home)/Library/Keychains/login.keychain-db"
    }

    /// Runs a `security` command with administrator privileges through `osascript`.
    /// - Parameters:
    ///   - command: Shell command to run, without the file path argument.
    ///   - path: Path appended to the command as a quoted argument.
    /// - Throws: `.userCancelled` when the prompt is dismissed, or `.trustCommandFailed` on other failures.
    private func runWithAdministratorPrivileges(command: String, path: String) async throws {
        let escapedPath = path.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\(command)\" & quoted form of \"\(escapedPath)\" with administrator privileges"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let pipe = Pipe()
        process.standardError = pipe
        process.standardOutput = pipe
        try process.run()
        process.waitUntilExit()
        if process.terminationStatus != 0 {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let message = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            if message.contains("-128") || message.localizedCaseInsensitiveContains("User canceled") || message.localizedCaseInsensitiveContains("User cancelled") {
                throw CertificateKitError.userCancelled
            }
            throw CertificateKitError.trustCommandFailed(message.isEmpty ? "osascript failed" : message)
        }
    }
}
