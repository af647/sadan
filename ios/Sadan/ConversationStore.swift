import Foundation
import SwiftUI

struct ChatMessage: Identifiable, Codable, Equatable {
    enum Role: String, Codable { case user, assistant }
    var id: UUID = UUID()
    var role: Role
    var content: String
    var createdAt: Date = Date()
}

struct SadanMemory: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var content: String
    var createdAt: Date = Date()
}

struct LocalArchive: Codable {
    var messages: [ChatMessage]
    var memories: [SadanMemory]
}

@MainActor
final class ConversationStore: ObservableObject {
    @Published private(set) var messages: [ChatMessage] = []
    @Published private(set) var memories: [SadanMemory] = []
    @Published var draft = ""
    @Published var notice = "对话只保存在这台设备上。"

    private let fileURL: URL = {
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root.appendingPathComponent("sadan-conversation.json")
    }()

    init() { load() }

    func send() {
        let value = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        messages.append(ChatMessage(role: .user, content: value))
        draft = ""
        notice = "消息已保存到本机。模型引擎接入后即可生成回复。"
        persist()
    }

    func addMemory(_ text: String) {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        memories.append(SadanMemory(content: value))
        persist()
    }

    func exportArchive() -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Sadan-Backup.json")
        do {
            let data = try JSONEncoder.sadan.encode(LocalArchive(messages: messages, memories: memories))
            try data.write(to: url, options: .atomic)
            return url
        } catch {
            notice = "备份失败：\(error.localizedDescription)"
            return nil
        }
    }

    func importArchive(from url: URL) {
        do {
            let access = url.startAccessingSecurityScopedResource()
            defer { if access { url.stopAccessingSecurityScopedResource() } }
            let archive = try JSONDecoder.sadan.decode(LocalArchive.self, from: Data(contentsOf: url))
            messages = archive.messages
            memories = archive.memories
            persist()
            notice = "备份已导入。"
        } catch { notice = "导入失败：\(error.localizedDescription)" }
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let archive = try? JSONDecoder.sadan.decode(LocalArchive.self, from: data) else { return }
        messages = archive.messages
        memories = archive.memories
    }

    private func persist() {
        do {
            let data = try JSONEncoder.sadan.encode(LocalArchive(messages: messages, memories: memories))
            try data.write(to: fileURL, options: .atomic)
        } catch { notice = "保存失败：\(error.localizedDescription)" }
    }
}

private extension JSONEncoder {
    static var sadan: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }
}

private extension JSONDecoder {
    static var sadan: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
