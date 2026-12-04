import SwiftUI
import UniformTypeIdentifiers
import UIKit

struct ChatView: View {
    @EnvironmentObject private var store: ConversationStore
    @State private var showingMemories = false
    @State private var showingImporter = false
    @State private var shareArchive: ShareableArchive?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                ChatHeader(
                    onMemories: { showingMemories = true },
                    onExport: exportArchive,
                    onImport: { showingImporter = true }
                )

                ConversationMessagesView()
            }
            .background(ChatBackgroundView())
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 5) {
                    ChatNoticeView()
                    ChatComposerView()
                }
                .background(.ultraThinMaterial)
            }
            .sheet(isPresented: $showingMemories) {
                MemoriesView(isPresented: $showingMemories)
            }
            .fileImporter(
                isPresented: $showingImporter,
                allowedContentTypes: [.json]
            ) { result in
                guard case .success(let url) = result else { return }
                store.importArchive(from: url)
            }
            .sheet(item: $shareArchive) { archive in
                ShareSheet(items: [archive.url])
            }
        }
    }

    private func exportArchive() {
        guard let url = store.exportArchive() else { return }
        shareArchive = ShareableArchive(url: url)
    }
}

private struct ChatHeader: View {
    let onMemories: () -> Void
    let onExport: () -> Void
    let onImport: () -> Void

    var body: some View {
        HStack {
            Text("Sadan")
                .font(.headline.weight(.semibold))

            Spacer()

            Menu {
                Button("记忆", systemImage: "brain", action: onMemories)
                Button("导出备份", systemImage: "square.and.arrow.up", action: onExport)
                Button("导入备份", systemImage: "square.and.arrow.down", action: onImport)
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
            }
            .accessibilityLabel("更多操作")
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
        .padding(.bottom, 8)
    }
}

private struct ConversationMessagesView: View {
    @EnvironmentObject private var store: ConversationStore

    var body: some View {
        Group {
            if store.messages.isEmpty {
                EmptyConversationView()
            } else {
                messagesList
            }
        }
    }

    private var messagesList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 14) {
                    ForEach(store.messages) { message in
                        MessageRowView(message: message)
                            .id(message.id)
                    }

                    if store.isGenerating {
                        GenerationStatusView()
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(maxWidth: .infinity)
            }
            .defaultScrollAnchor(.bottom)
            .scrollDismissesKeyboard(.interactively)
            .onAppear {
                scrollToLatest(using: proxy)
            }
            .onChange(of: store.messages.count) { _, _ in
                scrollToLatest(using: proxy)
            }
            .onChange(of: store.messages.last?.content) { _, _ in
                scrollToLatest(using: proxy)
            }
        }
    }

    private func scrollToLatest(using proxy: ScrollViewProxy) {
        guard let lastMessage = store.messages.last else { return }
        proxy.scrollTo(lastMessage.id, anchor: .bottom)
    }
}

private struct EmptyConversationView: View {
    var body: some View {
        VStack(spacing: 12) {
            Spacer(minLength: 28)

            Text("我在。")
                .font(.title2.weight(.semibold))

            Text("这里是只属于我们的对话空间。")
                .font(.subheadline)
                .foregroundStyle(.secondary)

            Spacer(minLength: 28)
        }
        .frame(maxWidth: .infinity)
    }
}

private struct MessageRowView: View {
    let message: ChatMessage

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            if message.role == .assistant {
                MessageBubbleView(message: message)
                Spacer(minLength: 34)
            } else {
                Spacer(minLength: 34)
                MessageBubbleView(message: message)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

private struct MessageBubbleView: View {
    let message: ChatMessage

    var body: some View {
        Text(displayText)
            .font(.body)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .textSelection(.enabled)
            .padding(.horizontal, 15)
            .padding(.vertical, 12)
            .foregroundStyle(message.role == .user ? Color.white : Color.primary)
            .background(
                bubbleColor,
                in: RoundedRectangle(cornerRadius: 19, style: .continuous)
            )
            .frame(maxWidth: 320, alignment: .leading)
            .layoutPriority(1)
    }

    private var displayText: String {
        message.content.isEmpty && message.role == .assistant ? " " : message.content
    }

    private var bubbleColor: Color {
        message.role == .user
            ? Color.purple.opacity(0.78)
            : Color(uiColor: .secondarySystemBackground)
    }
}

private struct GenerationStatusView: View {
    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
                .tint(.purple)

            Text("正在组织语言……")
                .font(.caption)
                .foregroundStyle(.secondary)

            Spacer()
        }
        .padding(.horizontal, 6)
    }
}

private struct ChatNoticeView: View {
    @EnvironmentObject private var store: ConversationStore
    @State private var modelProgress: Double?
    @State private var modelMessage: String?
    @State private var isModelActivityVisible = false

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(isModelActivityVisible ? (modelMessage ?? store.notice) : store.notice)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            if isModelActivityVisible, let modelProgress {
                ProgressView(value: modelProgress)
                    .tint(.purple)
                    .frame(maxWidth: .infinity)
            } else if isModelActivityVisible {
                ProgressView()
                    .tint(.purple)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 5)
        .onReceive(NotificationCenter.default.publisher(for: .sadanModelProgress)) { notification in
            let info = notification.userInfo ?? [:]
            modelMessage = info["message"] as? String
            modelProgress = info["progress"] as? Double
            isModelActivityVisible = info["active"] as? Bool ?? false
        }
    }
}

private struct ChatComposerView: View {
    @EnvironmentObject private var store: ConversationStore

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            messageField
            sendButton
        }
        .padding(.horizontal, 16)
        .padding(.top, 9)
        .padding(.bottom, 8)
    }

    private var messageField: some View {
        TextField("跟我说说话……", text: $store.draft, axis: .vertical)
            .lineLimit(1...5)
            .submitLabel(.send)
            .onSubmit {
                if !store.isGenerating {
                    store.send()
                }
            }
            .accessibilityLabel("发送给 Sadan 的消息")
            .padding(12)
            .background(
                Color(uiColor: .secondarySystemBackground),
                in: RoundedRectangle(cornerRadius: 18)
            )
    }

    private var sendButton: some View {
        VStack(spacing: 2) {
            Button(action: sendOrStop) {
                Image(systemName: store.isGenerating ? "stop.fill" : "arrow.up")
                    .font(.headline)
                    .frame(width: 44, height: 44)
                    .background(Color.purple, in: Circle())
                    .foregroundStyle(.white)
            }
            .accessibilityLabel(
                store.generationState == .stopping
                    ? "正在停止"
                    : (store.isGenerating ? "停止生成" : "发送消息")
            )
            .accessibilityHint(store.isGenerating ? "停止当前回复" : "发送输入的消息")
            .disabled(store.generationState == .stopping || sendIsDisabled)

            if store.generationState == .stopping {
                Text("正在停止…")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private var sendIsDisabled: Bool {
        !store.isGenerating &&
        store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendOrStop() {
        if store.isGenerating {
            store.stopGeneration()
        } else {
            store.send()
        }
    }
}

private struct ChatBackgroundView: View {
    var body: some View {
        LinearGradient(
            colors: [
                Color(red: 0.035, green: 0.025, blue: 0.065),
                Color(uiColor: .systemBackground),
                Color(red: 0.045, green: 0.025, blue: 0.075)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
        .ignoresSafeArea()
    }
}

private struct MemoriesView: View {
    @EnvironmentObject private var store: ConversationStore
    @Binding var isPresented: Bool
    @State private var memoryDraft = ""

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header

                List {
                    addMemorySection
                    savedMemoriesSection
                }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
    }

    private var header: some View {
        HStack {
            Text("Sadan 的记忆")
                .font(.headline.weight(.semibold))

            Spacer()

            Button("完成") {
                isPresented = false
            }
        }
        .padding()
    }

    private var addMemorySection: some View {
        Section {
            TextField("例如：我喜欢……", text: $memoryDraft, axis: .vertical)
                .lineLimit(1...4)

            Button("保存记忆", action: saveMemory)
                .disabled(
                    memoryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )

            Text(store.notice)
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            Text("添加一条记忆")
        } footer: {
            Text("记忆只保存在本机。也可以在聊天中使用“记住：内容”保存、“更新记忆：旧内容 => 新内容”修改，或“忘记：内容”删除。")
        }
    }

    private var savedMemoriesSection: some View {
        Section("已保存的记忆（\(store.memories.count)/500）") {
            if store.memories.isEmpty {
                Text("还没有保存记忆。你明确告诉 Sadan 要记住的内容，会出现在这里。")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.memories) { memory in
                    Text(memory.content)
                        .textSelection(.enabled)
                }
                .onDelete(perform: deleteMemories)
            }
        }
    }

    private func saveMemory() {
        let result = store.addMemory(memoryDraft)
        if result == "已保存到本机记忆。" {
            memoryDraft = ""
        }
    }

    private func deleteMemories(at offsets: IndexSet) {
        for offset in offsets.sorted(by: >) {
            guard store.memories.indices.contains(offset) else { continue }
            store.deleteMemory(id: store.memories[offset].id)
        }
    }
}

private struct ShareableArchive: Identifiable {
    let id = UUID()
    let url: URL
}

private struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(
            activityItems: items,
            applicationActivities: nil
        )
    }

    func updateUIViewController(
        _ controller: UIActivityViewController,
        context: Context
    ) {}
}
