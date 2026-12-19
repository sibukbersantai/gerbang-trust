import Foundation
import GerbangTrustCore

/// Talks to a self-hosted Gerbang server (see Sources/GerbangServer). The request and
/// response types come from GerbangTrustCore, the same code the server compiles.
struct GerbangClient: Sendable {
    let baseURL: URL
    var token: String?

    enum Failure: Error {
        /// The server answered with one of its error codes (docs/API.md).
        case server(status: Int, body: GerbangAPI.ErrorBody)
        /// No answer, or an answer that isn't the server's JSON.
        case unreachable
    }

    /// Phones reach the organisation's server at https://<organisation>. Plain http is used
    /// only for a server on this Mac or the local network while developing.
    static func baseURL(for organisation: String) -> URL? {
        #if DEBUG
        if let override = ProcessInfo.processInfo.environment["GERBANG_SERVER_URL"], let url = URL(string: override) {
            return url
        }
        #endif
        let host = organisation.split(separator: ":").first.map(String.init) ?? organisation
        let local = host == "localhost" || host == "127.0.0.1" || host.hasSuffix(".local")
        return URL(string: "\(local ? "http" : "https")://\(organisation)")
    }

    func enroll(_ request: GerbangAPI.EnrollRequest) async throws -> GerbangAPI.EnrollResponse {
        try await send("POST", "/v1/enroll", body: request)
    }

    func policy() async throws -> PolicyDocument {
        try await send("GET", "/v1/device/policy", body: Optional<String>.none)
    }

    /// Long poll: the server holds the request until an event arrives or `wait` seconds pass.
    func events(after cursor: UInt64, wait: Int) async throws -> [GerbangAPI.DeviceEvent] {
        let reply: GerbangAPI.EventsResponse = try await send("GET", "/v1/device/events?after=\(cursor)&wait=\(wait)",
                                                               body: Optional<String>.none,
                                                               timeout: TimeInterval(wait + 15))
        return reply.events
    }

    func answer(_ approvalID: String, _ answer: GerbangAPI.ApprovalAnswer) async throws -> GerbangAPI.ApprovalStatusResponse {
        let id = approvalID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? approvalID
        return try await send("POST", "/v1/device/approvals/\(id)", body: answer)
    }

    func renew(_ request: GerbangAPI.RenewRequest) async throws -> GerbangAPI.RenewResponse {
        try await send("POST", "/v1/device/renew", body: request)
    }

    private func send<Body: Encodable, Reply: Decodable>(_ method: String, _ path: String, body: Body?,
                                                          timeout: TimeInterval = 20) async throws -> Reply {
        guard let url = URL(string: path, relativeTo: baseURL) else { throw Failure.unreachable }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await GerbangClient.session.data(for: request)
        } catch {
            throw Failure.unreachable
        }
        guard let http = response as? HTTPURLResponse else { throw Failure.unreachable }
        guard (200..<300).contains(http.statusCode) else {
            if let body = try? JSONDecoder().decode(GerbangAPI.ErrorBody.self, from: data) {
                throw Failure.server(status: http.statusCode, body: body)
            }
            throw Failure.unreachable
        }
        do {
            return try JSONDecoder().decode(Reply.self, from: data)
        } catch {
            throw Failure.unreachable
        }
    }

    /// No cookies, no cache: every call carries only its bearer token.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.urlCache = nil
        config.waitsForConnectivity = false
        return URLSession(configuration: config)
    }()
}

/// This device's link to its organisation's server. Kept in the Keychain, this device only.
struct ServerLink: Codable, Equatable {
    var organisation: String
    var baseURL: URL
    var deviceID: String
    var token: String
    /// Last event sequence handled, so a restart doesn't replay old events.
    var cursor: UInt64

    var client: GerbangClient { GerbangClient(baseURL: baseURL, token: token) }

    private static let account = "server-link"
    private static let policyKey = "server-policy"

    static func load() -> ServerLink? {
        guard let data = Keychain.load(account: account) else { return nil }
        return try? JSONDecoder().decode(ServerLink.self, from: data)
    }

    static func save(_ link: ServerLink?) {
        guard let link, let data = try? JSONEncoder().encode(link) else {
            Keychain.delete(account: account)
            UserDefaults.standard.removeObject(forKey: policyKey)
            return
        }
        try? Keychain.save(data, account: account)
    }

    /// The policy the server sent last, used when MDM doesn't push one.
    static var savedPolicy: Data? {
        get { UserDefaults.standard.data(forKey: policyKey) }
        set { UserDefaults.standard.set(newValue, forKey: policyKey) }
    }
}
