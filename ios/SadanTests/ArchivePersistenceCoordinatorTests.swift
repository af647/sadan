import XCTest
@testable import Sadan

@MainActor
final class ArchivePersistenceCoordinatorTests: XCTestCase {
    func testSnapshotsAdvanceVersionAndPreserveArchiveContents() {
        let coordinator = ArchivePersistenceCoordinator(
            fileURL: URL(fileURLWithPath: "/tmp/sadan-archive-test.json"),
            initialPersistedVersion: 4
        )
        let message = ChatMessage(role: .user, content: "保留本地对话")
        let memory = SadanMemory(
            content: "用户确认喜欢黑紫色主题",
            source: .userConfirmed
        )

        let first = coordinator.makeSnapshot(messages: [message], memories: [memory])
        let second = coordinator.makeSnapshot(messages: [message], memories: [memory])

        XCTAssertEqual(first.version, 5)
        XCTAssertEqual(second.version, 6)
        XCTAssertEqual(first.messages.first?.content, message.content)
        XCTAssertEqual(first.memories.first?.content, memory.content)
        XCTAssertEqual(first.memories.first?.source, .userConfirmed)
        XCTAssertEqual(coordinator.currentVersion, 6)
    }

    func testImportedArchiveVersionAdvancesNextSnapshotWithoutGoingBackwards() {
        let coordinator = ArchivePersistenceCoordinator(
            fileURL: URL(fileURLWithPath: "/tmp/sadan-import-test.json"),
            initialPersistedVersion: 3
        )
        coordinator.advanceVersion(to: 20)
        coordinator.advanceVersion(to: 8)

        let snapshot = coordinator.makeSnapshot(messages: [], memories: [])

        XCTAssertEqual(snapshot.version, 21)
        XCTAssertEqual(coordinator.currentVersion, 21)
    }

    func testVersionDoesNotOverflowAtUInt64Maximum() {
        let coordinator = ArchivePersistenceCoordinator(
            fileURL: URL(fileURLWithPath: "/tmp/sadan-version-test.json"),
            initialPersistedVersion: UInt64.max
        )

        let snapshot = coordinator.makeSnapshot(messages: [], memories: [])

        XCTAssertEqual(snapshot.version, UInt64.max)
        XCTAssertEqual(coordinator.currentVersion, UInt64.max)
    }
}
