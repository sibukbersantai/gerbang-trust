import Foundation
import GerbangTrustCore
import Hummingbird
import NIOFoundationCompat

/// HTTP layer: parse, check the token, call the service, encode. No rules live here.
public enum GerbangRoutes {
    /// Longest wait for /v1/device/events?wait=N, in seconds.
    static let maxLongPoll = 30

    public static func makeRouter(service: GerbangService) -> Router<BasicRequestContext> {
        let router = Router()

        router.get("/healthz") { _, _ in
            try json(["status": "ok"])
        }

        // Enrolment: the setup code is the credential.
        router.post("/v1/enroll") { request, _ in
            try await respond {
                let body = try await decode(GerbangAPI.EnrollRequest.self, from: request)
                return try json(try await service.enroll(body), status: 201)
            }
        }

        // Device calls: Authorization: Bearer <deviceToken>
        router.get("/v1/device/policy") { request, _ in
            try await respond {
                let id = try await service.device(forToken: bearer(request))
                return try json(try await service.policy(forDevice: id))
            }
        }

        router.get("/v1/device/events") { request, _ in
            try await respond {
                let id = try await service.device(forToken: bearer(request))
                let after = request.uri.queryParameters["after"].flatMap { UInt64(String($0)) } ?? 0
                let wait = min(maxLongPoll, max(0, request.uri.queryParameters["wait"].flatMap { Int(String($0)) } ?? 0))
                var events = try await service.events(forDevice: id, after: after)
                var waited = 0
                while events.isEmpty, waited < wait * 2 {
                    try await Task.sleep(nanoseconds: 500_000_000)
                    waited += 1
                    events = try await service.events(forDevice: id, after: after)
                }
                return try json(GerbangAPI.EventsResponse(events: events))
            }
        }

        router.post("/v1/device/renew") { request, _ in
            try await respond {
                let id = try await service.device(forToken: bearer(request))
                let body = try await decode(GerbangAPI.RenewRequest.self, from: request)
                return try json(try await service.renew(device: id, body))
            }
        }

        router.post("/v1/device/approvals/:id") { request, context in
            try await respond {
                let device = try await service.device(forToken: bearer(request))
                let approvalID = try parameter("id", context)
                let body = try await decode(GerbangAPI.ApprovalAnswer.self, from: request)
                return try json(try await service.answer(approval: approvalID, fromDevice: device, body))
            }
        }

        // Integration calls: an identity provider, VPN or SSH hook asks for approval.
        router.post("/v1/approvals") { request, _ in
            try await respond {
                guard await service.canRequestApprovals(bearer(request)) else { throw ServiceError.unauthorized }
                let body = try await decode(GerbangAPI.ApprovalCreateRequest.self, from: request)
                return try json(try await service.requestApproval(body), status: 201)
            }
        }

        router.get("/v1/approvals/:id") { request, context in
            try await respond {
                guard await service.canRequestApprovals(bearer(request)) else { throw ServiceError.unauthorized }
                return try json(try await service.approvalStatus(try parameter("id", context)))
            }
        }

        // Admin calls: Authorization: Bearer <GERBANG_ADMIN_TOKEN>
        router.post("/v1/admin/setup-codes") { request, _ in
            try await admin(request, service) {
                let body = try await decode(GerbangAPI.SetupCodeRequest.self, from: request)
                return try json(try await service.createSetupCode(body), status: 201)
            }
        }
        router.get("/v1/admin/devices") { request, _ in
            try await admin(request, service) { try json(await service.deviceList()) }
        }
        router.post("/v1/admin/devices/:id/revoke") { request, context in
            try await admin(request, service) {
                try await service.revoke(device: try parameter("id", context))
                return try json(["status": "revoked"])
            }
        }
        router.post("/v1/admin/users/:user/lock") { request, context in
            try await admin(request, service) {
                try await service.lock(user: try parameter("user", context))
                return try json(["status": "locked"])
            }
        }
        router.post("/v1/admin/users/:user/unlock") { request, context in
            try await admin(request, service) {
                try await service.unlock(user: try parameter("user", context))
                return try json(["status": "unlocked"])
            }
        }
        router.post("/v1/admin/users/:user/sign-out") { request, context in
            try await admin(request, service) {
                try await service.signOut(user: try parameter("user", context))
                return try json(["status": "signed_out"])
            }
        }
        router.get("/v1/admin/policy") { request, _ in
            try await admin(request, service) { try json(await service.currentPolicy()) }
        }
        router.put("/v1/admin/policy") { request, _ in
            try await admin(request, service) {
                let body = try await decode(PolicyDocument.self, from: request)
                try await service.setPolicy(body)
                return try json(await service.currentPolicy())
            }
        }
        router.get("/v1/admin/audit") { request, _ in
            try await admin(request, service) { try json(await service.auditTrail()) }
        }

        return router
    }

    // MARK: Helpers

    static func bearer(_ request: Request) -> String? {
        guard let header = request.headers[.authorization] else { return nil }
        let prefix = "Bearer "
        guard header.hasPrefix(prefix) else { return nil }
        return String(header.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
    }

    static func parameter(_ name: String, _ context: BasicRequestContext) throws -> String {
        guard let value = context.parameters.get(name), !value.isEmpty else { throw ServiceError.badRequest }
        return value.removingPercentEncoding ?? value
    }

    static func decode<T: Decodable>(_ type: T.Type, from request: Request) async throws -> T {
        let buffer = try await request.body.collect(upTo: 256 * 1024)
        do {
            return try JSONDecoder().decode(T.self, from: buffer)
        } catch {
            throw ServiceError.badRequest
        }
    }

    static func json<T: Encodable>(_ value: T, status: Int = 200) throws -> Response {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let data = try encoder.encode(value)
        return Response(status: .init(code: status),
                        headers: [.contentType: "application/json; charset=utf-8", .cacheControl: "no-store"],
                        body: .init(byteBuffer: ByteBuffer(data: data)))
    }

    static func respond(_ work: () async throws -> Response) async throws -> Response {
        do {
            return try await work()
        } catch let error as ServiceError {
            return try json(GerbangAPI.ErrorBody(error: error.code, message: error.message), status: error.status)
        }
    }

    static func admin(_ request: Request, _ service: GerbangService,
                      _ work: () async throws -> Response) async throws -> Response {
        try await respond {
            guard await service.isAdmin(bearer(request)) else { throw ServiceError.unauthorized }
            return try await work()
        }
    }
}

/// Builds the runnable server application.
public func makeGerbangApplication(config: ServerConfig) throws -> some ApplicationProtocol {
    let service = try GerbangService(config: config)
    let router = GerbangRoutes.makeRouter(service: service)
    return Application(router: router,
                       configuration: .init(address: .hostname(config.host, port: config.port), serverName: "gerbang"))
}
