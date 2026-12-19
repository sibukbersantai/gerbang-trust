import Foundation
import GerbangTrustCore

/// Everything the server remembers. Saved as one JSON file after each change
/// (written to a temporary file, then moved into place, so a crash can't leave half a file).
struct ServerState: Codable {
    struct SetupCode: Codable {
        var user: String
        var createdAt: Date
        var expiresAt: Date
        var usedAt: Date?
    }

    struct Device: Codable {
        var id: String
        var user: String
        var name: String
        var platform: String
        var publicKey: Data
        var tokenHash: Data
        var enrolledAt: Date
        var expiresAt: Date
        var lastSeenAt: Date?
        var revoked: Bool
        var lastSequence: UInt64
        var events: [GerbangAPI.DeviceEvent]
    }

    struct Approval: Codable {
        var id: String
        var user: String
        var application: String
        var location: String?
        var createdAt: Date
        var expiresAt: Date
        var number: Int
        var options: [Int]
        var status: GerbangAPI.ApprovalStatus
        var decidedByDevice: String?
    }

    var setupCodes: [String: SetupCode] = [:]
    var devices: [String: Device] = [:]
    var lockedUsers: Set<String> = []
    var approvals: [String: Approval] = [:]
    var policy: PolicyDocument
    var audit: [AuditLog.Entry] = []

    init(policy: PolicyDocument) { self.policy = policy }
}

/// Reads and writes ServerState. Nil file means memory only.
struct StateFile: Sendable {
    let url: URL?

    func load() throws -> ServerState? {
        guard let url, FileManager.default.fileExists(atPath: url.path) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try decoder.decode(ServerState.self, from: Data(contentsOf: url))
    }

    func save(_ state: ServerState) throws {
        guard let url else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        encoder.outputFormatting = [.sortedKeys]
        let data = try encoder.encode(state)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url, options: .atomic)
        #if os(Linux) || os(macOS)
        // The file holds token hashes and device keys: owner read/write only.
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        #endif
    }
}
