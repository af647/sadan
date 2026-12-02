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
            ZStack {
                ZStack {
                    LinearGradient(
                        colors: [
                            Color(red: 0.018, green: 0.012, blue: 0.045),
                            Color(red: 0.065, green: 0.022, blue: 0.12),
                            Color(red: 0.018, green: 0.012, blue: 0.048)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    RadialGradient(
                        colors: [Color(red: 0.38, green: 0.20, blue: 0.72).opacity(0.22), .clear],
                        center: .topTrailing,
                        startRadius: 8,
                        endRadius: 360
                    )
                    RadialGradient(
                        colors: [Color(red: 0.22, green: 0.12, blue: 0.48).opacity(0.16), .clear],
                        center: .bottomLeading,
                        startRadius: 4,
                        endRadius: 320
                    )
                }
                .ignoresSafeArea()

                VStack(spacing: 0) {
                    ConversationMessagesView()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    ChatNoticeView()
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .toolbar(.hidden, for: .navigationBar)
            .preferredColorScheme(.dark)
            .safeAreaInset(edge: .top, spacing: 0) {
                ChatHeaderView {
                    showingMemories = true
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ChatComposerView()
            }
            .onChange(of: store.isGenerating) { wasGenerating, isGenerating in
                if wasGenerating && !isGenerating {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
            }
            .onChange(of: store.notice) { _, notice in
                if notice.contains("失败") || notice.contains("错误") {
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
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
            .background {
                Color(red: 0.018, green: 0.012, blue: 0.045)
                    .ignoresSafeArea()
            }
        }
    }

    private func exportArchive() {
        guard let url = store.exportArchive() else { return }
        shareArchive = ShareableArchive(url: url)
    }
}

private struct ChatHeaderView: View {
    let onSettings: () -> Void

    var body: some View {
        HStack {
            Spacer(minLength: 44)
            Text("Sadan")
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .tracking(0.2)
                .foregroundStyle(.white)
            Spacer()
            Button(action: onSettings) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 18, weight: .regular))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .accessibilityLabel("记忆与设置")
        }
        .padding(.leading, 18)
        .padding(.trailing, 12)
        .frame(height: 54)
        .background {
            Rectangle()
                .fill(Color(red: 0.075, green: 0.055, blue: 0.12))
                .overlay(Color(red: 0.34, green: 0.22, blue: 0.52).opacity(0.12))
                .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.22), Color.white.opacity(0.035)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 0.7)
        }
    }
}

private struct SoftPressButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.9 : 1.0)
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
                LazyVStack(spacing: 12) {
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
                .animation(
                    .spring(response: 0.4, dampingFraction: 0.7),
                    value: store.messages.count
                )
            }
            .scrollIndicators(.hidden)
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
        VStack(spacing: 8) {
            Spacer()
            Text("我在。")
                .font(.title2.weight(.medium))
                .foregroundStyle(.white)
            Text("想说什么，就告诉我。")
                .font(.subheadline)
                .foregroundStyle(.white.opacity(0.78))
            Spacer()
        }
        .frame(maxWidth: .infinity)
    }
}

private struct MessageRowView: View {
    @EnvironmentObject private var store: ConversationStore
    let message: ChatMessage
    let showsCursor: Bool

    var body: some View {
        HStack(alignment: .bottom) {
            if message.role == .assistant {
                if showsCursor && message.content.isEmpty {
                    ModelLoadingCard(
                        status: store.modelLoadingStatus ?? "正在准备本地模型…",
                        progress: store.downloadProgress,
                        isDownloading: store.isDownloadingModel
                    )
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    MessageBubbleView(message: message, showsCursor: showsCursor)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Spacer(minLength: 44)
                MessageBubbleView(message: message, showsCursor: false)
            }
        }
    }
}

private struct ModelLoadingCard: View {
    let status: String
    let progress: Double
    let isDownloading: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if isDownloading {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.title2)
                    .foregroundStyle(Color.purple.opacity(0.95))
            } else {
                ProgressView()
                    .controlSize(.regular)
            }
            VStack(alignment: .leading, spacing: 8) {
                if isDownloading {
                    HStack(alignment: .firstTextBaseline) {
                        Text("正在下载本地大模型…")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.white)
                        Spacer(minLength: 8)
                        Text("约 \(Int((progress * 100).rounded()))%")
                            .font(.subheadline.monospacedDigit().weight(.semibold))
                            .foregroundStyle(.white)
                    }
                    ProgressView(value: progress)
                        .progressViewStyle(.linear)
                        .tint(Color(red: 0.66, green: 0.42, blue: 1.0))
                    Text("约 2.4 GB，首次需联网下载，请保持 Wi-Fi 畅通")
                        .font(.caption2)
                        .foregroundStyle(.white.opacity(0.68))
                } else {
                    Text("正在准备 Sadan")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.white)
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.white.opacity(0.78))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .stroke(Color.white.opacity(0.15), lineWidth: 0.5)
        }
        .frame(maxWidth: 300, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct MessageBubbleView: View {
    let message: ChatMessage
    let showsCursor: Bool
    private var isUser: Bool { message.role == .user }
    private var bubbleShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
    }

    var body: some View {
        Group {
            bubbleText(cursorVisible: showsCursor)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .foregroundStyle(.white)
        .background {
            bubbleShape
                .fill(.ultraThinMaterial)
                .overlay {
                    bubbleShape.fill(
                        LinearGradient(
                            colors: isUser
                                ? [
                                    Color(red: 0.48, green: 0.29, blue: 0.88).opacity(0.72),
                                    Color(red: 0.27, green: 0.15, blue: 0.54).opacity(0.58)
                                ]
                                : [
                                    Color.white.opacity(0.13),
                                    Color(red: 0.52, green: 0.35, blue: 0.78).opacity(0.10)
                                ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                }
        }
        .overlay {
            bubbleShape.stroke(
                LinearGradient(
                    colors: [
                        Color.white.opacity(isUser ? 0.30 : 0.22),
                        Color.white.opacity(0.045)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 0.8
            )
        }
        .shadow(color: Color.black.opacity(0.16), radius: 12, x: 0, y: 6)
        .frame(maxWidth: 310, alignment: isUser ? .trailing : .leading)
    }

    private func bubbleText(cursorVisible: Bool) -> some View {
        Text(message.content + (cursorVisible ? "▌" : ""))
            .font(.body)
            .textSelection(.enabled)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private struct ChatNoticeView: View {
    @EnvironmentObject private var store: ConversationStore

    var body: some View {
        Text(store.notice)
            .font(.caption2)
            .foregroundStyle(.white.opacity(0.76))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 18)
            .padding(.top, 4)
            .padding(.bottom, 4)
    }
}

private struct ChatComposerView: View {
    @EnvironmentObject private var store: ConversationStore

    var body: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("发消息……", text: $store.draft, axis: .vertical)
                .font(.body)
                .lineLimit(1...5)
                .submitLabel(.send)
                .onSubmit(sendMessage)
                .accessibilityLabel("发送给 Sadan 的消息")
                .tint(Color.white.opacity(0.9))
                .padding(.horizontal, 17)
                .padding(.vertical, 12)
                .background {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .fill(Color(red: 0.16, green: 0.13, blue: 0.21))
                        .overlay {
                            RoundedRectangle(cornerRadius: 28, style: .continuous)
                                .fill(Color.white.opacity(0.035))
                        }
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 28, style: .continuous)
                        .stroke(Color.white.opacity(0.17), lineWidth: 0.8)
                }

            Button(action: sendOrStop) {
                Image(systemName: store.isGenerating ? "stop.fill" : "arrow.up")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(.white)
                    .frame(width: 48, height: 48)
                    .background(Capsule().fill(Color(red: 0.43, green: 0.27, blue: 0.78)))
                    .contentShape(Capsule())
            }
            .accessibilityLabel(store.isGenerating ? "停止生成" : "发送消息")
            .buttonStyle(SoftPressButtonStyle())
            .disabled(store.generationState == .stopping || sendIsDisabled)
        }
        .padding(.horizontal, 18)
        .padding(.top, 10)
        .padding(.bottom, 10)
        .background {
            Rectangle()
                .fill(Color(red: 0.075, green: 0.055, blue: 0.12))
                .overlay(Color(red: 0.30, green: 0.20, blue: 0.44).opacity(0.14))
                .ignoresSafeArea(edges: .bottom)
        }
        .overlay(alignment: .top) {
            Rectangle()
                .fill(
                    LinearGradient(
                        colors: [Color.white.opacity(0.20), Color.white.opacity(0.035)],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .frame(height: 0.7)
        }
    }

    private var sendIsDisabled: Bool {
        !store.isGenerating &&
        store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private func sendMessage() {
        guard !store.isGenerating else { return }
        guard !sendIsDisabled else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        store.send()
    }

    private func sendOrStop() {
        if store.isGenerating {
            store.stopGeneration()
        } else {
            sendMessage()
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
                }
            }
        }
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
            Button("导入备份", systemImage: "square.and.arrow.down", action: onImport)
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
