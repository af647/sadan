import SwiftUI
import UniformTypeIdentifiers
import UIKit
import PhotosUI

struct ChatView: View {
    @EnvironmentObject private var store: ConversationStore
    @State private var showingMemories = false
    @State private var showingImporter = false
    @State private var shareArchive: ShareableArchive?
    @State private var showingPhotoPicker = false
    @State private var showingAttachmentImporter = false
    @State private var selectedPhotos: [PhotosPickerItem] = []
    @State private var photoData: [Data] = []
    @State private var selectedFileNames: [String] = []

    var body: some View {
        NavigationStack {
            ZStack {
                Color(uiColor: .systemBackground)
                    .ignoresSafeArea()

                ConversationMessagesView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .toolbar(.hidden, for: .navigationBar)
            .preferredColorScheme(.light)
            .safeAreaInset(edge: .top, spacing: 0) {
                ChatHeaderView(
                    onMemories: { showingMemories = true },
                    onImportBackup: { showingImporter = true },
                    onExportBackup: exportArchive
                )
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ChatComposerView(
                    onChoosePhotos: { showingPhotoPicker = true },
                    onChooseFiles: { showingAttachmentImporter = true },
                    photoData: photoData,
                    fileNames: selectedFileNames,
                    onRemoveAttachments: {
                        selectedPhotos = []
                        photoData = []
                        selectedFileNames = []
                    }
                )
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
            .photosPicker(
                isPresented: $showingPhotoPicker,
                selection: $selectedPhotos,
                maxSelectionCount: 8,
                matching: .images
            )
            .onChange(of: selectedPhotos) { _, items in
                Task {
                    var loaded: [Data] = []
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self) {
                            loaded.append(data)
                        }
                    }
                    photoData = loaded
                }
            }
            .fileImporter(
                isPresented: $showingAttachmentImporter,
                allowedContentTypes: [.image, .pdf, .plainText, .data],
                allowsMultipleSelection: true
            ) { result in
                guard case .success(let urls) = result else { return }
                selectedFileNames.append(contentsOf: urls.map(\\.lastPathComponent))
            }
            .sheet(item: $shareArchive) { archive in
                ShareSheet(items: [archive.url])
            }
            .background {
                Color(uiColor: .systemBackground)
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
    let onMemories: () -> Void
    let onImportBackup: () -> Void
    let onExportBackup: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            Button(action: onMemories) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 21, weight: .medium))
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("打开记忆")

            Text("Sadan")
                .font(.system(size: 22, weight: .semibold))
                .tracking(-0.4)
                .foregroundStyle(.primary)

            Spacer(minLength: 12)

            Menu {
                Button(action: onImportBackup) {
                    Label("导入备份", systemImage: "square.and.arrow.down")
                }
                Button(action: onExportBackup) {
                    Label("导出备份", systemImage: "square.and.arrow.up")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 21, weight: .medium))
                    .frame(width: 40, height: 40)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("更多选项")
        }
        .foregroundStyle(.primary)
        .buttonStyle(SoftPressButtonStyle())
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background {
            Color(uiColor: .systemBackground)
                .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.primary.opacity(0.06))
                .frame(height: 0.5)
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
        .contentShape(Rectangle())
        .onTapGesture {
            UIApplication.shared.sendAction(
                #selector(UIResponder.resignFirstResponder),
                to: nil,
                from: nil,
                for: nil
            )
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
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.primary)
            Text("想说什么，就告诉我。")
                .font(.system(size: 17))
                .foregroundStyle(.secondary)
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

    var body: some View {
        Group {
            bubbleText(cursorVisible: showsCursor)
                .font(.system(size: 17, weight: .regular))
                .foregroundStyle(.primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(isUser ? 12 : 0)
                .background {
                    if isUser {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(Color(uiColor: .secondarySystemBackground))
                    }
                }
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
        .padding(.vertical, 5)
    }

    private func bubbleText(cursorVisible: Bool) -> some View {
        Text(message.content + (cursorVisible ? "▌" : ""))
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
    let onChoosePhotos: () -> Void
    let onChooseFiles: () -> Void
    let photoData: [Data]
    let fileNames: [String]
    let onRemoveAttachments: () -> Void

    private var hasDraft: Bool {
        !store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var hasAttachments: Bool {
        !photoData.isEmpty || !fileNames.isEmpty
    }

    var body: some View {
        VStack(spacing: 8) {
            if hasAttachments {
                HStack(spacing: 8) {
                    ForEach(Array(photoData.enumerated()), id: \\.offset) { _, data in
                        if let image = UIImage(data: data) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 58, height: 58)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                    if !fileNames.isEmpty {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(fileNames, id: \\.self) { name in
                                Label(name, systemImage: "doc")
                                    .font(.system(size: 12, weight: .medium))
                                    .lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    Button(action: onRemoveAttachments) {
                        Image(systemName: "xmark.circle.fill")
                            .font(.system(size: 20))
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityLabel("移除附件")
                }
                .padding(.horizontal, 8)
                .padding(.top, 4)

                Text("附件选择与预览已启用；当前本地模型暂不支持识别图片或读取附件内容。")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 8)
            }

            HStack(alignment: .bottom, spacing: 8) {
                Menu {
                    Button(action: onChoosePhotos) {
                        Label("上传图片", systemImage: "photo")
                    }
                    Button(action: onChooseFiles) {
                        Label("上传文件", systemImage: "paperclip")
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(.primary)
                        .frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("添加图片或文件")

                TextField("发消息给 Sadan", text: $store.draft, axis: .vertical)
                    .font(.system(size: 17))
                    .lineSpacing(3)
                    .lineLimit(1...6)
                    .submitLabel(.send)
                    .onSubmit(sendMessage)
                    .accessibilityLabel("发送给 Sadan 的消息")
                    .tint(.primary)
                    .padding(.vertical, 8)
                    .frame(minHeight: 44, alignment: .center)

                Button(action: sendOrStop) {
                    Image(systemName: store.isGenerating ? "stop.fill" : "arrow.up")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .background {
                            Circle()
                                .fill(sendIsDisabled
                                      ? Color(uiColor: .tertiaryLabel).opacity(0.48)
                                      : Color(red: 0.0, green: 47.0 / 255.0, blue: 167.0 / 255.0))
                        }
                        .contentShape(Circle())
                }
                .accessibilityLabel(store.isGenerating ? "停止生成" : "发送消息")
                .buttonStyle(SoftPressButtonStyle())
                .disabled(store.generationState == .stopping || sendIsDisabled)
                .frame(width: 44, height: 44)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemBackground))
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 8)
        .background {
            Color(uiColor: .systemBackground)
                .ignoresSafeArea(edges: .bottom)
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: store.draft.isEmpty)
    }

    private var sendIsDisabled: Bool {
        !store.isGenerating && !hasDraft
    }

    private func sendMessage() {
        guard !store.isGenerating, !sendIsDisabled else { return }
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
