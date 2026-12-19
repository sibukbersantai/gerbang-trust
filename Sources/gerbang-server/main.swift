import Foundation
import GerbangServer
import Hummingbird

do {
    let config = try ServerConfig.fromEnvironment()
    let app = try makeGerbangApplication(config: config)
    print("Gerbang server for \(config.organisation) on \(config.host):\(config.port)")
    try await app.runService()
} catch let problem as ServerConfig.Problem {
    FileHandle.standardError.write(Data("gerbang-server: \(problem.description)\nSee docs/SELF_HOSTING.md.\n".utf8))
    exit(1)
}
