import XCTest
@testable import GerbangTrustCore

final class AuditLogTests: XCTestCase {
    func testIntactChainVerifies() {
        var log = AuditLog(hash: fnv)
        log.append("allow mail.example.com", at: t0)
        log.append("deny other.org", at: t0.addingTimeInterval(1))
        log.append("approve req-1", at: t0.addingTimeInterval(2))
        XCTAssertNil(AuditLog.firstBrokenEntry(in: log.entries, hash: fnv))
        XCTAssertEqual(log.entries[1].previousHash, log.entries[0].hash)
    }

    func testEditedEntryIsDetected() {
        var log = AuditLog(hash: fnv)
        log.append("deny other.org", at: t0)
        log.append("approve req-1", at: t0)
        log.append("allow mail.example.com", at: t0)
        var entries = log.entries
        let e = entries[1]
        entries[1] = AuditLog.Entry(index: e.index, timestamp: e.timestamp, event: "deny req-1",
                                    previousHash: e.previousHash, hash: e.hash)
        XCTAssertEqual(AuditLog.firstBrokenEntry(in: entries, hash: fnv), 1)
    }

    func testDeletedEntryIsDetected() {
        var log = AuditLog(hash: fnv)
        for i in 0..<4 { log.append("event \(i)", at: t0) }
        var entries = log.entries
        entries.remove(at: 2)
        XCTAssertEqual(AuditLog.firstBrokenEntry(in: entries, hash: fnv), 2)
    }
}
