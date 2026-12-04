import Foundation

/// Owns archive snapshot versioning and serialized disk writes independently of chat UI state.
/// Callers provide immutable value snapshots; this coordinator never reads or mutates the store.
@MainActor
final class ArchivePersistenceCoordinator {
    private let writer: PersistenceWriter
    private var version: UInt64

    var currentVersion: UInt64 { version }

    init(fileURL: URL, initialPersistedVersion: UInt64 = 0) {
        version = initialPersistedVersion
        writer = PersistenceWriter(
            fileURL: fileURL,
            initialPersistedVersion: initialPersistedVersion
        )
    }

    func advanceVersion(to importedVersion: UInt64) {
        version = max(version, importedVersion)
    }

    func makeSnapshot(
        messages: [ChatMessage],
        memories: [SadanMemory]
    ) -> PersistenceSnapshot {
        if version < UInt64.max { version += 1 }
        return PersistenceSnapshot(
            version: version,
            messages: messages.map {
                MessageDTO(
                    id: $0.id,
                    role: $0.role.rawValue,
                    content: $0.content,
                    createdAt: $0.createdAt,
                    imageURL: $0.imageURL
                )
            },
            memories: memories.map {
                MemoryDTO(
                    id: $0.id,
                    content: $0.content,
                    createdAt: $0.createdAt,
                    source: $0.source
                )
            }
        )
    }

    func queue(
        messages: [ChatMessage],
        memories: [SadanMemory],
        onResult: @escaping @MainActor @Sendable (PersistenceFlushResult) -> Void
    ) {
        let snapshot = makeSnapshot(messages: messages, memories: memories)
        writer.offerSnapshot(snapshot)
        let writer = self.writer
        Task {
            let result = await writer.flush(snapshot)
            onResult(result)
        }
    }

    func offerLatestSnapshot(
        messages: [ChatMessage],
        memories: [SadanMemory]
    ) {
        writer.offerSnapshot(makeSnapshot(messages: messages, memories: memories))
    }

    func persistPendingIfIdle() {
        writer.persistPendingIfIdle()
    }

    func flush(
        messages: [ChatMessage],
        memories: [SadanMemory],
        timeout: Duration = .seconds(3)
    ) async -> PersistenceFlushResult {
        let snapshot = makeSnapshot(messages: messages, memories: memories)
        return await writer.flush(snapshot, timeout: timeout)
    }
}
