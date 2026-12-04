import Foundation

struct MessageDTO: Codable, Sendable {
    let id: UUID
    let role: String
    let content: String
    let createdAt: Date?
    let imageURL: URL?
}

struct MemoryDTO: Codable, Sendable {
    let id: UUID
    let content: String
    let createdAt: Date
    let source: MemorySource
}

extension MemoryDTO {
    private enum CodingKeys: String, CodingKey {
        case id, content, createdAt, source
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        content = try values.decode(String.self, forKey: .content)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        // Maintain compatibility with snapshots written before provenance existed.
        source = try values.decodeIfPresent(MemorySource.self, forKey: .source) ?? .legacyUnverified
    }
}

struct PersistenceSnapshot: Codable, Sendable {
    let version: UInt64
    let messages: [MessageDTO]
    let memories: [MemoryDTO]
}

enum PersistenceFlushResult: Sendable {
    case saved(persistedVersion: UInt64, at: Date)
    case failed(targetVersion: UInt64, attemptedVersion: UInt64, message: String)
    case noSnapshot
}

@MainActor
final class PersistenceWriter {
    private struct Waiter {
        let targetVersion: UInt64
        let continuation: CheckedContinuation<PersistenceFlushResult, Never>
        var timeoutTask: Task<Void, Never>?
    }

    private enum WriteOutcome: Sendable {
        case success(Date)
        case failure(String)
    }

    private let fileURL: URL
    private var latestSnapshot: PersistenceSnapshot?
    private var persistedVersion: UInt64
    private var lastPersistedAt: Date?
    private var lastAttemptedVersion: UInt64?
    private var lastFailedVersion: UInt64?
    private var inFlightVersion: UInt64?
    private var inFlightTask: Task<WriteOutcome, Never>?
    private var waiters: [UUID: Waiter] = [:]

    init(fileURL: URL, initialPersistedVersion: UInt64 = 0) {
        self.fileURL = fileURL
        self.persistedVersion = initialPersistedVersion
    }

    func offerSnapshot(_ snapshot: PersistenceSnapshot) {
        guard latestSnapshot == nil || snapshot.version > latestSnapshot!.version else { return }
        latestSnapshot = snapshot
    }

    func flush(
        _ snapshot: PersistenceSnapshot,
        timeout: Duration = .seconds(3)
    ) async -> PersistenceFlushResult {
        if snapshot.version <= persistedVersion {
            return .saved(
                persistedVersion: persistedVersion,
                at: lastPersistedAt ?? Date()
            )
        }
        offerSnapshot(snapshot)

        return await withCheckedContinuation { continuation in
            let waiterID = UUID()
            var waiter = Waiter(
                targetVersion: snapshot.version,
                continuation: continuation,
                timeoutTask: nil
            )
            waiter.timeoutTask = Task { [weak self] in
                try? await Task.sleep(for: timeout)
                guard !Task.isCancelled else { return }
                self?.timeoutWaiter(waiterID)
            }
            waiters[waiterID] = waiter
            startWriteIfNeeded(force: true)
        }
    }

    func persistPendingIfIdle() {
        startWriteIfNeeded(force: false)
    }

    private func startWriteIfNeeded(force: Bool) {
        guard inFlightTask == nil,
              let snapshot = latestSnapshot,
              snapshot.version > persistedVersion else { return }
        if !force, lastFailedVersion == snapshot.version { return }

        let attemptedVersion = snapshot.version
        let destination = fileURL
        lastAttemptedVersion = attemptedVersion
        inFlightVersion = attemptedVersion

        let task = Task.detached(priority: .utility) {
            do {
                try Self.write(snapshot, to: destination)
                return WriteOutcome.success(Date())
            } catch {
                return WriteOutcome.failure(error.localizedDescription)
            }
        }
        inFlightTask = task

        Task { [weak self] in
            let outcome = await task.value
            self?.handleWriteResult(outcome, attemptedVersion: attemptedVersion)
        }
    }

    private func handleWriteResult(
        _ outcome: WriteOutcome,
        attemptedVersion: UInt64
    ) {
        inFlightTask = nil
        inFlightVersion = nil

        switch outcome {
        case .success(let date):
            persistedVersion = max(persistedVersion, attemptedVersion)
            lastPersistedAt = date
            lastFailedVersion = nil
            resumeSavedWaiters(at: date)
            if let latestSnapshot, latestSnapshot.version > persistedVersion {
                startWriteIfNeeded(force: false)
            }

        case .failure(let message):
            lastFailedVersion = attemptedVersion
            resumeFailedWaiters(through: attemptedVersion, message: message)
            if let latestSnapshot, latestSnapshot.version > attemptedVersion {
                startWriteIfNeeded(force: false)
            }
        }
    }

    private func resumeSavedWaiters(at date: Date) {
        let readyIDs = waiters.compactMap { id, waiter in
            waiter.targetVersion <= persistedVersion ? id : nil
        }
        for id in readyIDs {
            guard let waiter = waiters.removeValue(forKey: id) else { continue }
            waiter.timeoutTask?.cancel()
            waiter.continuation.resume(
                returning: .saved(persistedVersion: persistedVersion, at: date)
            )
        }
    }

    private func resumeFailedWaiters(
        through attemptedVersion: UInt64,
        message: String
    ) {
        let failedIDs = waiters.compactMap { id, waiter in
            waiter.targetVersion <= attemptedVersion ? id : nil
        }
        for id in failedIDs {
            guard let waiter = waiters.removeValue(forKey: id) else { continue }
            waiter.timeoutTask?.cancel()
            waiter.continuation.resume(
                returning: .failed(
                    targetVersion: waiter.targetVersion,
                    attemptedVersion: attemptedVersion,
                    message: message
                )
            )
        }
    }

    private func timeoutWaiter(_ id: UUID) {
        guard let waiter = waiters.removeValue(forKey: id) else { return }
        let attemptedVersion = inFlightVersion ?? lastAttemptedVersion ?? waiter.targetVersion
        waiter.continuation.resume(
            returning: .failed(
                targetVersion: waiter.targetVersion,
                attemptedVersion: attemptedVersion,
                message: "flush timed out"
            )
        )
    }

    private nonisolated static func write(
        _ snapshot: PersistenceSnapshot,
        to fileURL: URL
    ) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(snapshot)
        guard data.count <= 32 * 1_024 * 1_024 else {
            throw PersistenceWriterError.fileTooLarge
        }

        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication],
            ofItemAtPath: fileURL.path
        )
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var protectedURL = fileURL
        try protectedURL.setResourceValues(values)
    }
}

private enum PersistenceWriterError: LocalizedError {
    case fileTooLarge

    var errorDescription: String? {
        "本机记录文件超过 32 MB，未保存。"
    }
}
