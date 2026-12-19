import Foundation

/// Everything the server needs to start, read from environment variables so it runs
/// the same way in Docker, systemd or a laptop.
public struct ServerConfig: Sendable {
    /// Public host name of this server, like gerbang.example.com. Phones reach the server at
    /// https://<organisation>, and setup links carry it.
    public var organisation: String
    /// Bearer token for /v1/admin. At least 24 characters.
    public var adminToken: String
    /// Bearer token for systems that ask for sign-in approvals (an identity provider hook,
    /// a VPN, an SSH PAM module). Falls back to the admin token when not set.
    public var integrationToken: String?
    /// Where state is saved. Nil keeps everything in memory (tests, demos).
    public var dataFile: URL?
    public var host: String
    public var port: Int
    public var deviceLifetime: TimeInterval
    public var setupCodeLifetime: TimeInterval
    public var approvalLifetime: TimeInterval

    public init(organisation: String, adminToken: String, integrationToken: String? = nil,
                dataFile: URL? = nil, host: String = "0.0.0.0", port: Int = 8080,
                deviceLifetime: TimeInterval = 90 * 24 * 3600,
                setupCodeLifetime: TimeInterval = 7 * 24 * 3600,
                approvalLifetime: TimeInterval = 60) {
        self.organisation = organisation
        self.adminToken = adminToken
        self.integrationToken = integrationToken
        self.dataFile = dataFile
        self.host = host
        self.port = port
        self.deviceLifetime = deviceLifetime
        self.setupCodeLifetime = setupCodeLifetime
        self.approvalLifetime = approvalLifetime
    }

    public enum Problem: Error, Equatable, CustomStringConvertible {
        case missing(String)
        case invalid(String, String)

        public var description: String {
            switch self {
            case .missing(let name): return "\(name) is not set."
            case .invalid(let name, let why): return "\(name) is not valid: \(why)"
            }
        }
    }

    /// Reads GERBANG_ORGANISATION, GERBANG_ADMIN_TOKEN, GERBANG_INTEGRATION_TOKEN,
    /// GERBANG_DATA_FILE, GERBANG_HOST, GERBANG_PORT and GERBANG_DEVICE_DAYS.
    public static func fromEnvironment(_ env: [String: String] = ProcessInfo.processInfo.environment) throws -> ServerConfig {
        guard let org = env["GERBANG_ORGANISATION"]?.trimmingCharacters(in: .whitespaces), !org.isEmpty else {
            throw Problem.missing("GERBANG_ORGANISATION")
        }
        guard !org.contains("/"), !org.contains(" ") else {
            throw Problem.invalid("GERBANG_ORGANISATION", "use a host name like gerbang.example.com, without https://")
        }
        guard let admin = env["GERBANG_ADMIN_TOKEN"], !admin.isEmpty else { throw Problem.missing("GERBANG_ADMIN_TOKEN") }
        guard admin.count >= 24 else { throw Problem.invalid("GERBANG_ADMIN_TOKEN", "use at least 24 characters") }
        if let integration = env["GERBANG_INTEGRATION_TOKEN"], !integration.isEmpty, integration.count < 24 {
            throw Problem.invalid("GERBANG_INTEGRATION_TOKEN", "use at least 24 characters")
        }
        var config = ServerConfig(organisation: org.lowercased(), adminToken: admin)
        if let integration = env["GERBANG_INTEGRATION_TOKEN"], !integration.isEmpty { config.integrationToken = integration }
        if let file = env["GERBANG_DATA_FILE"], !file.isEmpty { config.dataFile = URL(fileURLWithPath: file) }
        if let host = env["GERBANG_HOST"], !host.isEmpty { config.host = host }
        if let port = env["GERBANG_PORT"] {
            guard let value = Int(port), (1...65535).contains(value) else { throw Problem.invalid("GERBANG_PORT", "use 1 to 65535") }
            config.port = value
        }
        if let days = env["GERBANG_DEVICE_DAYS"] {
            guard let value = Int(days), (1...3650).contains(value) else { throw Problem.invalid("GERBANG_DEVICE_DAYS", "use 1 to 3650") }
            config.deviceLifetime = TimeInterval(value) * 24 * 3600
        }
        return config
    }
}
