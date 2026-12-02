import SwiftUI
import UniformTypeIdentifiers
import UIKit

// Trigger the first automatic IPA build after enabling push workflows.

struct ChatView: View {
    @EnvironmentObject private var store: ConversationStore
    @State private var showingMemories = false
    @State private var showingImporter = false
    @State private var shareArchive: ShareableArchive?

    var body: some View {
        NavigationStack {
            ZStack {
                ChatBackgroundView()

                VStack(spacing: 0) {
                    ConversationMessagesView()
                    ChatNoticeView()
                    ChatComposerView()
                }
            }
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("Sadan")
                        .font(.system(size: 20, weight: .semibold, design: .rounded))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [Color(red: 0.91, green: 0.76, blue: 1), .purple, .indigo],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .shadow(color: .purple.opacity(0.55), radius: 9)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showingMemories = true
                    } label: {
                        Image(systemName: "gearshape")
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.purple)
                            .shadow(color: .purple.opacity(0.6), radius: 7)
                    }
                    .accessibilityLabel("记忆与设置")
                }
            }
            .toolbarBackground(.ultraThinMaterial, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .sheet(isPresented: $showingMemories) {
                MemoriesView(
                    isPresented: $showingMemories,
                    onExport: exportArchive,
                    onImport: { showingImporter = true }
                )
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

private struct ChatBackgroundView: View {
    var body: some View {
        GeometryReader { geometry in
            ZStack {
                LinearGradient(
                    colors: [
                        Color(red: 0.05, green: 0.02, blue: 0.10),
                        Color(red: 0.025, green: 0.015, blue: 0.065),
                        .black
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )

                RadialGradient(
                    colors: [Color.purple.opacity(0.27), .clear],
                    center: .init(x: 0.12, y: 0.12),
                    startRadius: 8,
                    endRadius: geometry.size.width * 0.9
                )

                RadialGradient(
                    colors: [Color.indigo.opacity(0.19), .clear],
                    center: .init(x: 0.94, y: 0.72),
                    startRadius: 4,
                    endRadius: geometry.size.width * 0.78
                )

                Circle()
                    .stroke(Color.purple.opacity(0.08), lineWidth: 1)
                    .frame(width: geometry.size.width * 0.92)
                    .blur(radius: 0.5)
                    .offset(x: geometry.size.width * 0.43, y: -geometry.size.height * 0.24)

                Circle()
                    .fill(Color.purple.opacity(0.09))
                    .frame(width: geometry.size.width * 0.55)
                    .blur(radius: 85)
                    .offset(x: -geometry.size.width * 0.48, y: geometry.size.height * 0.28)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
            .clipped()
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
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
                        MessageRowView(
                            message: message,
                            showsCursor: store.isGenerating && message.id == store.messages.last?.id
                        )
                        .id(message.id)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 14)
            }
            .scrollIndicators(.hidden)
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
        VStack(spacing: 9) {
            Spacer()
            Text("我在。")
                .font(.title2.weight(.medium))
                .foregroundStyle(.white)
                .shadow(color: .purple.opacity(0.45), radius: 12)
            Text("想说什么，就告诉我。")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.58))
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

private struct MessageRowView: View {
    let message: ChatMessage
    let showsCursor: Bool

    var body: some View {
        HStack(alignment: .bottom) {
            if message.role == .assistant {
                MessageBubbleView(message: message, showsCursor: showsCursor)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Spacer(minLength: 44)
                MessageBubbleView(message: message, showsCursor: false)
            }
        }
    }
}

private struct MessageBubbleView: View {
    let message: ChatMessage
    let showsCursor: Bool
    private var isUser: Bool { message.role == .user }
    private let bubbleShape = RoundedRectangle(cornerRadius: 20, style: .continuous)

    var body: some View {
        Group {
            if showsCursor {
                TimelineView(.periodic(from: .now, by: 0.5)) { context in
                    bubbleText(cursorVisible: context.date.timeIntervalSinceReferenceDate
                        .truncatingRemainder(dividingBy: 1) < 0.5)
                }
            } else {
                bubbleText(cursorVisible: false)
            }
        }
        .padding(.horizontal, 15)
        .padding(.vertical, 11)
        .foregroundStyle(.white)
        .background {
            if isUser {
                bubbleShape.fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.62, green: 0.22, blue: 0.94),
                            Color(red: 0.31, green: 0.22, blue: 0.78),
                            Color(red: 0.25, green: 0.20, blue: 0.58)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
            } else {
                bubbleShape.fill(.ultraThinMaterial)
            }
        }
        .overlay {
            bubbleShape.stroke(
                isUser ? Color.white.opacity(0.18) : Color.purple.opacity(0.34),
                lineWidth: 1
            )
        }
        .shadow(
            color: isUser ? Color.purple.opacity(0.42) : Color.purple.opacity(0.13),
            radius: isUser ? 9 : 7,
            y: 3
        )
        .frame(maxWidth: 310, alignment: isUser ? .trailing : .leading)
    }

    private func bubbleText(cursorVisible: Bool) -> some View {
        Text(message.content + (cursorVisible ? "▌" : ""))
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ChatNoticeView: View {
    @EnvironmentObject private var store: ConversationStore

    var body: some View {
        Text(store.notice)
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.56))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.top, 4)
    }
}

private struct ChatComposerView: View {
    @EnvironmentObject private var store: ConversationStore

    var body: some View {
        HStack(alignment: .bottom, spacing: 11) {
            TextField("发消息……", text: $store.draft, axis: .vertical)
                .lineLimit(1...5)
                .submitLabel(.send)
                .onSubmit {
                    if !store.isGenerating {
                        store.send()
                    }
                }
                .accessibilityLabel("发送给 Sadan 的消息")
                .tint(.purple)
                .foregroundStyle(.white)
                .padding(.horizontal, 17)
                .padding(.vertical, 12)
                .background(.ultraThinMaterial, in: Capsule())
                .overlay {
                    Capsule()
                        .stroke(Color.purple.opacity(0.38), lineWidth: 1)
                }
                .shadow(color: .purple.opacity(0.23), radius: 10, y: 2)

            Button(action: sendOrStop) {
                Image(systemName: store.isGenerating ? "stop.fill" : "arrow.up")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(
                        LinearGradient(
                            colors: [.purple, Color(red: 0.38, green: 0.22, blue: 0.88)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        in: Circle()
                    )
                    .overlay {
                        Circle().stroke(Color.white.opacity(0.2), lineWidth: 1)
                    }
                    .shadow(color: .purple.opacity(0.58), radius: 11, y: 3)
            }
            .accessibilityLabel(store.isGenerating ? "停止生成" : "发送消息")
            .disabled(store.generationState == .stopping || sendIsDisabled)
        }
        .padding(.horizontal, 14)
        .padding(.top, 10)
        .padding(.bottom, 9)
        .background {
            LinearGradient(
                colors: [.clear, Color.black.opacity(0.16)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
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

private struct MemoriesView: View {
    @EnvironmentObject private var store: ConversationStore
    @Binding var isPresented: Bool
    let onExport: () -> Void
    let onImport: () -> Void
    @State private var memoryDraft = ""

    var body: some View {
        NavigationStack {
            List {
                addMemorySection
                savedMemoriesSection
                backupSection
            }
            .navigationTitle("记忆")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("完成") {
                        isPresented = false
                    }
                    .foregroundStyle(.purple)
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private var addMemorySection: some View {
        Section {
            TextField("例如：我喜欢……", text: $memoryDraft, axis: .vertical)
                .lineLimit(1...4)

            Button("保存记忆", action: saveMemory)
                .tint(.purple)
                .disabled(
                    memoryDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )

            Text(store.notice)
                .font(.caption)
                .foregroundStyle(.secondary)
        } header: {
            Text("添加记忆")
        } footer: {
            Text("记忆只保存在本机。也可以在聊天中使用“记住：内容”、“更新记忆：旧内容 => 新内容”或“忘记：内容”。")
        }
    }

    private var savedMemoriesSection: some View {
        Section("已保存的记忆（\(store.memories.count)/500）") {
            if store.memories.isEmpty {
                Text("还没有保存记忆。")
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

    private var backupSection: some View {
        Section("备份") {
            Button("导出本机记录", systemImage: "square.and.arrow.up", action: onExport)
                .tint(.purple)
            Button("导入备份", systemImage: "square.and.arrow.down", action: onImport)
                .tint(.purple)
        }
    }

    private func saveMemory() {
        let result = store.addMemory(memoryDraft)
        if result == "记忆已添加，正在保存到本机。" {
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
