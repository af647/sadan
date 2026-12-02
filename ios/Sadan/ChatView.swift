import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct ChatView: View {
    @EnvironmentObject private var store: ConversationStore
    @State private var showingMemories = false
    @State private var showingImporter = false
    @State private var shareURL: URL?
    @State private var memoryDraft = ""

    private var stageMood: SadanMood {
        guard let reply = store.messages.last(where: { $0.role == .assistant })?.content else { return .neutral }
        return SadanMood.infer(from: reply)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                SadanStageView(mood: stageMood, isSpeaking: store.isGenerating)
                    .frame(height: 350)
                    .overlay(alignment: .bottomLeading) {
                        Text("拖动旋转 · 双指缩放 · 轻触互动")
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.72))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 7)
                            .background(.black.opacity(0.28), in: Capsule())
                            .padding(12)
                    }
                if store.messages.isEmpty {
                    VStack(spacing: 8) {
                        Text("我在。").font(.title3.weight(.semibold))
                        Text("Sadan 的本地 AI · 触摸她，或和她说话")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 12) {
                                ForEach(store.messages) { message in
                                    HStack {
                                        if message.role == .assistant {
                                            bubble(message).frame(maxWidth: .infinity, alignment: .leading)
                                        } else {
                                            Spacer(minLength: 42)
                                            bubble(message)
                                        }
                                    }
                                    .id(message.id)
                                }
                                if store.isGenerating {
                                    HStack {
                                        ProgressView().tint(.purple)
                                        Text("Sadan 正在想……")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                        Spacer()
                                    }
                                    .padding(.horizontal, 6)
                                }
                            }
                            .padding()
                        }
                        .onChange(of: store.messages.count) { _, _ in
                            if let last = store.messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                        .onChange(of: store.messages.last?.content) { _, _ in
                            if let last = store.messages.last { proxy.scrollTo(last.id, anchor: .bottom) }
                        }
                    }
                }

                Text(store.notice)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)

                HStack(alignment: .bottom, spacing: 10) {
                    TextField("跟我说说话……", text: $store.draft, axis: .vertical)
                        .lineLimit(1...5)
                        .submitLabel(.send)
                        .onSubmit {
                            if !store.isGenerating { store.send() }
                        }
                        .accessibilityLabel("发送给 Sadan 的消息")
                        .padding(12)
                        .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 18))
                    Button(action: store.isGenerating ? store.stopGeneration : store.send) {
                        Image(systemName: store.isGenerating ? "stop.fill" : "arrow.up")
                            .font(.headline)
                            .frame(width: 44, height: 44)
                            .background(.purple, in: Circle())
                            .foregroundStyle(.white)
                    }
                    .accessibilityLabel(store.isGenerating ? "停止生成" : "发送消息")
                    .accessibilityHint(store.isGenerating ? "停止当前回复" : "发送输入的消息")
                    .disabled(!store.isGenerating && store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding()
            }
            .navigationTitle("Sadan")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("记忆", systemImage: "brain") { showingMemories = true }
                        Button("导出备份", systemImage: "square.and.arrow.up") { shareURL = store.exportArchive() }
                        Button("导入备份", systemImage: "square.and.arrow.down") { showingImporter = true }
                    } label: { Image(systemName: "ellipsis.circle") }
                }
            }
            .sheet(isPresented: $showingMemories) { memoriesSheet }
            .fileImporter(isPresented: $showingImporter, allowedContentTypes: [.json]) { result in
                if case .success(let url) = result { store.importArchive(from: url) }
            }
            .sheet(item: $shareURL) { url in ShareSheet(items: [url]) }
        }
    }

    private func bubble(_ message: ChatMessage) -> some View {
        Text(message.content.isEmpty && message.role == .assistant ? " " : message.content)
            .padding(13)
            .foregroundStyle(message.role == .user ? .white : .primary)
            .background(message.role == .user ? Color.purple.opacity(0.78) : Color(uiColor: .secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: 17))
            .frame(maxWidth: 310, alignment: message.role == .user ? .trailing : .leading)
    }

    private var memoriesSheet: some View {
        NavigationStack {
            List {
                Section {
                    TextField("例如：我喜欢……", text: $memoryDraft, axis: .vertical)
                        .lineLimit(1...4)
                    Button("保存记忆") {
                        store.addMemory(memoryDraft)
                        memoryDraft = ""
                    }
                    .disabled(memoryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                } header: {
                    Text("添加一条记忆")
                } footer: {
                    Text("记忆只保存在本机。也可以在聊天中使用“记住：内容”保存、“更新记忆：旧内容 => 新内容”修改，或“忘记：内容”删除。")
                }
                Section("已保存的记忆（\(store.memories.count)/500）") {
                    if store.memories.isEmpty {
                        Text("还没有保存记忆。你明确告诉 Sadan 要记住的内容，会出现在这里。")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.memories) { memory in
                            Text(memory.content)
                                .textSelection(.enabled)
                        }
                        .onDelete { offsets in
                            for offset in offsets.sorted(by: >) {
                                guard store.memories.indices.contains(offset) else { continue }
                                store.deleteMemory(id: store.memories[offset].id)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Sadan 的记忆")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") { showingMemories = false }
                }
            }
        }
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}
