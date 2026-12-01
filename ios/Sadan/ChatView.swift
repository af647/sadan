import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct ChatView: View {
    @EnvironmentObject private var store: ConversationStore
    @State private var showingMemories = false
    @State private var showingImporter = false
    @State private var shareURL: URL?
    @State private var memoryDraft = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if store.messages.isEmpty {
                    Spacer()
                    VStack(spacing: 12) {
                        Image(systemName: "bubble.left.and.bubble.right.fill")
                            .font(.system(size: 42))
                            .foregroundStyle(.purple)
                        Text("我在。").font(.title2.weight(.semibold))
                        Text("Sadan 的本地 AI")
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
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
                Section("添加一条记忆") {
                    TextField("例如：我喜欢……", text: $memoryDraft)
                    Button("保存记忆") {
                        store.addMemory(memoryDraft)
                        memoryDraft = ""
                    }
                }
                Section("已保存的记忆") {
                    ForEach(store.memories) { memory in Text(memory.content) }
                        .onDelete { offsets in
                            for offset in offsets.sorted(by: >) {
                                guard store.memories.indices.contains(offset) else { continue }
                                store.deleteMemory(id: store.memories[offset].id)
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

private extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}
