import Foundation

/// A tamper-evident, on-device record of security decisions (what was allowed,
/// blocked, approved). Each entry stores the hash of the previous one, so
/// editing or deleting a middle entry breaks the chain.
/// The hash function is injected: CryptoKit SHA-256 on iOS, anything in tests.
public struct AuditLog: Sendable {
    public struct Entry: Equatable, Sendable, Codable {
        public let index: Int
        public let timestamp: Date
        public let event: String
        public let previousHash: Data
        public let hash: Data
    }

    public enum RestoreError: Error, Equatable, Sendable {
        /// The saved chain was edited or truncated; the index is the first entry that fails.
        case brokenChain(at: Int)
    }

    public typealias HashFunction = @Sendable (Data) -> Data

    public private(set) var entries: [Entry] = []
    private let hashFunction: HashFunction

    public init(hash: @escaping HashFunction) { hashFunction = hash }

    /// Restores a saved log (for example, the server's log file) and refuses it if the chain is broken.
    public init(restoring saved: [Entry], hash: @escaping HashFunction) throws {
        if let broken = AuditLog.firstBrokenEntry(in: saved, hash: hash) {
            throw RestoreError.brokenChain(at: broken)
        }
        hashFunction = hash
        entries = saved
    }

    static func material(index: Int, timestamp: Date, event: String, previousHash: Data) -> Data {
        var data = Data("\(index)|\(Int64(timestamp.timeIntervalSince1970 * 1000))|\(event)|".utf8)
        data.append(previousHash)
        return data
    }

    @discardableResult
    public mutating func append(_ event: String, at timestamp: Date) -> Entry {
        let previous = entries.last?.hash ?? Data()
        let index = entries.count
        let hash = hashFunction(AuditLog.material(index: index, timestamp: timestamp, event: event, previousHash: previous))
        let entry = Entry(index: index, timestamp: timestamp, event: event, previousHash: previous, hash: hash)
        entries.append(entry)
        return entry
    }

    /// Returns the index of the first entry that does not verify, or nil if the whole chain is intact.
    public static func firstBrokenEntry(in entries: [Entry], hash: HashFunction) -> Int? {
        var previous = Data()
        for (position, entry) in entries.enumerated() {
            let expected = hash(material(index: position, timestamp: entry.timestamp, event: entry.event, previousHash: previous))
            if entry.index != position || entry.previousHash != previous || entry.hash != expected { return position }
            previous = entry.hash
        }
        return nil
    }
}
