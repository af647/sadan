import SwiftUI
import UniformTypeIdentifiers
import UIKit
import PhotosUI
import ImageIO

struct ChatView: View {
    @EnvironmentObject private var store: ConversationStore
    @State private var showingMemories = false
    @State private var showingNewConversationConfirmation = false
    @State private var showingImporter = false
    @State private var shareArchive: ShareableArchive?

    var body: some View {
        NavigationStack {
            ZStack {
                ZStack {
                    Color(uiColor: .systemBackground)
                }
                .ignoresSafeArea()

                ConversationMessagesView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                ChatHeaderView(
                    onNewConversation: { showingNewConversationConfirmation = true },
                    onSettings: { showingMemories = true },
                    onImport: { showingImporter = true },
                    onExport: exportArchive
                )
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
            .alert("开启新对话？", isPresented: $showingNewConversationConfirmation) {
                Button("取消", role: .cancel) {}
                Button("开启新对话", role: .destructive) {
                    Task { await store.startNewConversation() }
                }
            } message: {
                Text("当前对话会先保存到本机，然后清空当前窗口。")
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
                Color(uiColor: .systemBackground).ignoresSafeArea()
            }
        }
    }

    private func exportArchive() {
        guard let url = store.exportArchive() else { return }
        shareArchive = ShareableArchive(url: url)
    }
}

private struct ChatHeaderView: View {
    let onNewConversation: () -> Void
    let onSettings: () -> Void
    let onImport: () -> Void
    let onExport: () -> Void

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onNewConversation) {
                Image(systemName: "square.and.pencil")
                    .font(.system(size: 18))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SoftPressButtonStyle())
            .accessibilityLabel("新建对话")

            Spacer(minLength: 0)
            Text("Sadan")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.primary)
            Spacer(minLength: 0)

            Menu {
                Button(action: onSettings) {
                    Label("设置与记忆", systemImage: "gearshape")
                }
                Button(action: onImport) {
                    Label("导入备份", systemImage: "square.and.arrow.down")
                }
                Button(action: onExport) {
                    Label("导出备份", systemImage: "square.and.arrow.up")
                }
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 17))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(SoftPressButtonStyle())
            .accessibilityLabel("设置")
        }
        .padding(.horizontal, 16)
        .frame(height: 52)
        .background(Color(uiColor: .systemBackground).opacity(0.98))
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color(uiColor: .separator).opacity(0.25))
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
                LazyVStack(spacing: 24) {
                    ForEach(store.messages) { message in
                        MessageRowView(
                            message: message,
                            showsCursor: (store.isGenerating || store.isAnalyzingImage) && message.id == store.messages.last?.id
                        )
                        .id(message.id)
                    }
                }
                .padding(.horizontal, 24)
                .padding(.top, 18)
                .padding(.bottom, 36)
                .animation(
                    .spring(response: 0.4, dampingFraction: 0.7),
                    value: store.messages.count
                )
            }
            .scrollIndicators(.hidden)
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
            Spacer()
            Text("我在。")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(.primary)
            Text("这里是只属于我们的对话空间。")
                .font(.system(size: 14))
                .foregroundStyle(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
        .padding(.vertical, 28)
    }
}

private struct MessageRowView: View {
    @EnvironmentObject private var store: ConversationStore
    let message: ChatMessage
    let showsCursor: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            if message.role == .assistant {
                if message.content.isEmpty && showsCursor {
                    ProgressView()
                        .controlSize(.small)
                        .tint(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    MessageBubbleView(
                        message: message,
                        isStreaming: showsCursor && !message.content.isEmpty,
                        canRegenerate: store.canRegenerate(messageID: message.id),
                        onRegenerate: { store.regenerate(messageID: message.id) },
                        onDelete: {}
                    )
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                Spacer(minLength: 0)
                MessageBubbleView(
                    message: message,
                    isStreaming: false,
                    canRegenerate: false,
                    onRegenerate: {},
                    onDelete: { store.deleteMessage(id: message.id) }
                )
                .frame(maxWidth: UIScreen.main.bounds.width * 0.75, alignment: .trailing)
            }
        }
    }
}

private struct MessageBubbleView: View {
    let message: ChatMessage
    var isStreaming: Bool = false
    let canRegenerate: Bool
    let onRegenerate: () -> Void
    let onDelete: () -> Void
    private var isUser: Bool { message.role == .user }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let imageURL = message.imageURL,
               let image = UIImage(contentsOfFile: imageURL.path) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: 120, height: 120)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .accessibilityLabel("用户发送的图片")
            }

            if !message.content.isEmpty {
                if isUser || isStreaming {
                    Text(message.content)
                        .font(.system(size: 16))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Text((try? AttributedString(markdown: message.content)) ?? AttributedString(message.content))
                        .font(.system(size: 16))
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, isUser ? 10 : 6)
        .padding(.horizontal, isUser ? 14 : 12)
        .lineSpacing(3)
        .background {
            if isUser { Color(uiColor: .secondarySystemBackground) }
        }
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
        .contextMenu {
            Button {
                UIPasteboard.general.string = message.content
            } label: {
                Label("复制文本", systemImage: "doc.on.doc")
            }
            .disabled(message.content.isEmpty)

            if isUser {
                Button(role: .destructive, action: onDelete) {
                    Label("删除这条", systemImage: "trash")
                }
            } else {
                Button(action: onRegenerate) {
                    Label("重新生成", systemImage: "arrow.clockwise")
                }
                .disabled(!canRegenerate)
            }
        }
    }
}

private struct ChatComposerView: View {
    @EnvironmentObject private var store: ConversationStore
    @State private var showingPhotoPicker = false
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var photoLoadTask: Task<Void, Never>?
    @State private var photoSelectionID = UUID()
    @State private var isLoadingPhoto = false
    @State private var selectedPhoto: UIImage?
    @State private var selectedPhotoURL: URL?
    @State private var isAnalyzingImage = false
    @State private var imageAnalysisTask: Task<Void, Never>?
    @State private var attachmentNotice: String?

    private var hasDraft: Bool {
        !store.draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        VStack(spacing: 4) {
            if store.isAnalyzingImage || isAnalyzingImage {
                VStack(spacing: 6) {
                    Text(store.imageAnalysisStatus.isEmpty
                         ? "Sadan 正在准备图片分析…"
                         : store.imageAnalysisStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .center)

                    if let progress = store.imageAnalysisProgress {
                        ProgressView(value: min(max(progress, 0), 1))
                            .tint(Color(red: 0, green: 0.18, blue: 0.65))
                            .animation(.linear(duration: 0.2), value: progress)
                    } else {
                        ProgressView()
                            .controlSize(.small)
                            .tint(.secondary)
                    }
                }
                .padding(.horizontal, 4)
            }

            if store.isDownloadingModel {
                VStack(spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(store.modelLoadingStatus ?? "Sadan 正在准备本地模型…")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Spacer(minLength: 8)
                        if store.modelLoadingStatus?.contains("检查本地模型缓存") != true {
                            Text("\(Int((store.downloadProgress * 100).rounded()))%")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                    if store.downloadProgress > 0 || store.modelLoadingStatus?.contains("下载") == true {
                        ProgressView(value: min(max(store.downloadProgress, 0), 1))
                            .tint(Color(red: 0, green: 0.18, blue: 0.65))
                            .animation(.linear(duration: 0.2), value: store.downloadProgress)
                    }
                }
                .padding(.horizontal, 4)
            }

            HStack(alignment: .center, spacing: 12) {
                Button {
                    showingPhotoPicker = true
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 20))
                        .foregroundStyle(.secondary)
                        .frame(width: 32, height: 32)
                        .contentShape(Rectangle())
                }
                .buttonStyle(SoftPressButtonStyle())
                .disabled(isAnalyzingImage || store.isGenerating || store.isRunningLocalTask)
                .accessibilityLabel("添加照片")

                TextField("发消息给 Sadan", text: $store.draft, axis: .vertical)
                    .font(.system(size: 16))
                    .lineLimit(1...5)
                    .padding(.vertical, 8)
                    .submitLabel(.send)
                    .onSubmit(sendMessage)
                    .disabled(isAnalyzingImage || store.isGenerating || store.isRunningLocalTask)
                    .accessibilityLabel("发送给 Sadan 的消息")

                Button(action: sendOrStop) {
                    Image(systemName: (store.isGenerating || isAnalyzingImage) ? "stop.fill" : (store.isRunningLocalTask ? "hourglass" : "arrow.up"))
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(hasDraft || selectedPhotoURL != nil ? .white : .secondary)
                        .frame(width: 32, height: 32)
                        .background {
                            Circle().fill(
                                (hasDraft || selectedPhotoURL != nil)
                                    ? Color(red: 0, green: 0.18, blue: 0.65)
                                    : Color(uiColor: .systemGray5)
                            )
                        }
                }
                .accessibilityLabel(isAnalyzingImage ? "取消图片分析" : (store.isGenerating ? "停止生成" : (store.isRunningLocalTask ? "正在本机搜索" : "发送消息")))
                .buttonStyle(SoftPressButtonStyle())
                .disabled(store.generationState == .stopping || store.isRunningLocalTask || sendIsDisabled)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .fill(Color(uiColor: .secondarySystemBackground))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 24, style: .continuous)
                    .stroke(Color(uiColor: .separator).opacity(0.3), lineWidth: 0.5)
            )
            .animation(.easeInOut(duration: 0.2), value: store.draft.isEmpty)
            .overlay(alignment: .topLeading) {
                if let selectedPhoto {
                    HStack(spacing: 6) {
                        Image(uiImage: selectedPhoto)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 42, height: 42)
                            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        Text("发送后由本地视觉模型分析")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                        Button {
                            self.selectedPhoto = nil
                            if let selectedPhotoURL {
                                try? FileManager.default.removeItem(at: selectedPhotoURL)
                            }
                            selectedPhotoURL = nil
                            selectedPhotoItem = nil
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityLabel("移除图片")
                    }
                    .padding(8)
                    .background(Color(uiColor: .secondarySystemBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .offset(y: -58)
                }
            }
            .photosPicker(isPresented: $showingPhotoPicker, selection: $selectedPhotoItem, matching: .images)
            .onChange(of: selectedPhotoItem) { _, item in
                photoLoadTask?.cancel()
                let selectionID = UUID()
                photoSelectionID = selectionID
                isLoadingPhoto = item != nil

                guard let item else {
                    selectedPhoto = nil
                    if let selectedPhotoURL {
                        try? FileManager.default.removeItem(at: selectedPhotoURL)
                    }
                    selectedPhotoURL = nil
                    return
                }

                photoLoadTask = Task {
                    do {
                        guard let data = try await item.loadTransferable(type: Data.self) else {
                            throw NSError(domain: "SadanAttachment", code: 6, userInfo: [NSLocalizedDescriptionKey: "无法读取所选图片。"])
                        }
                        guard data.count <= 40 * 1_024 * 1_024 else {
                            throw NSError(domain: "SadanAttachment", code: 7, userInfo: [NSLocalizedDescriptionKey: "原始图片超过 40 MB，请选择较小的图片。"])
                        }
                        guard !Task.isCancelled, photoSelectionID == selectionID else { return }
                        guard let (image, jpeg) = Self.makePreviewAndJPEG(from: data) else {
                            throw NSError(domain: "SadanAttachment", code: 8, userInfo: [NSLocalizedDescriptionKey: "图片格式暂不支持或文件已损坏。"])
                        }

                        let directory = FileManager.default.temporaryDirectory
                            .appendingPathComponent("SadanAttachments", isDirectory: true)
                        try FileManager.default.createDirectory(
                            at: directory,
                            withIntermediateDirectories: true
                        )
                        let imageURL = directory.appendingPathComponent(UUID().uuidString + ".jpg")
                        try jpeg.write(to: imageURL, options: .atomic)

                        guard !Task.isCancelled, photoSelectionID == selectionID else {
                            try? FileManager.default.removeItem(at: imageURL)
                            return
                        }
                        if let previousURL = selectedPhotoURL {
                            try? FileManager.default.removeItem(at: previousURL)
                        }
                        selectedPhoto = image
                        selectedPhotoURL = imageURL
                        isLoadingPhoto = false
                    } catch is CancellationError {
                        if photoSelectionID == selectionID { isLoadingPhoto = false }
                    } catch {
                        guard photoSelectionID == selectionID else { return }
                        isLoadingPhoto = false
                        attachmentNotice = "图片暂时无法读取：\(error.localizedDescription)"
                    }
                }
            }
            .alert("附件提示", isPresented: Binding(
                get: { attachmentNotice != nil },
                set: { if !$0 { attachmentNotice = nil } }
            )) {
                Button("好", role: .cancel) { attachmentNotice = nil }
            } message: {
                Text(attachmentNotice ?? "")
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
        .background {
            Color(uiColor: .systemBackground)
                .ignoresSafeArea(edges: .bottom)
        }
    }

    /// Downsamples large camera images before decoding to keep peak memory predictable.
    private static func makePreviewAndJPEG(from data: Data) -> (UIImage, Data)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1024,
            kCGImageSourceShouldCacheImmediately: false
        ]
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return nil
        }
        let image = UIImage(cgImage: cgImage)
        guard let jpeg = image.jpegData(compressionQuality: 0.82) else { return nil }
        return (image, jpeg)
    }

    private var sendIsDisabled: Bool {
        isLoadingPhoto || store.isRunningLocalTask || (!store.isGenerating && !isAnalyzingImage && !hasDraft && selectedPhotoURL == nil)
    }

    private func sendMessage() {
        guard !store.isGenerating, !store.isRunningLocalTask, !isAnalyzingImage, !isLoadingPhoto,
              hasDraft || selectedPhotoURL != nil else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        guard let imageURL = selectedPhotoURL else {
            store.send()
            return
        }

        let question = store.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let userQuestion = question.isEmpty ? "请描述这张图片。" : question
        let pending: (replyID: UUID, imageURL: URL)
        do {
            // Put the image in the transcript immediately. A slow first-time model
            // download must not make the user's attachment appear to have vanished.
            pending = try store.beginImageConversation(
                imageURL: imageURL,
                question: userQuestion
            )
        } catch {
            attachmentNotice = error.localizedDescription
            return
        }

        isAnalyzingImage = true
        imageAnalysisTask = Task {
            defer {
                isAnalyzingImage = false
                imageAnalysisTask = nil
            }
            do {
                let analysis = try await store.analyzeImage(
                    at: pending.imageURL,
                    question: userQuestion
                )
                try Task.checkCancellation()
                store.completeImageConversation(replyID: pending.replyID, analysis: analysis)
                selectedPhoto = nil
                selectedPhotoURL = nil
                selectedPhotoItem = nil
                try? FileManager.default.removeItem(at: imageURL)
            } catch is CancellationError {
                store.failImageConversation(
                    replyID: pending.replyID,
                    message: "图片分析已取消。图片仍保留在聊天记录中。"
                )
            } catch {
                store.failImageConversation(
                    replyID: pending.replyID,
                    message: "图片分析失败：\(error.localizedDescription)"
                )
                attachmentNotice = error.localizedDescription
            }
        }
    }

    private func sendOrStop() {
        if isAnalyzingImage {
            imageAnalysisTask?.cancel()
        } else if store.isGenerating {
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
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color(uiColor: .systemGroupedBackground))
            .font(.system(size: 16))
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
                .font(.system(size: 16))
                .lineLimit(1...4)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(Color(uiColor: .secondarySystemGroupedBackground),
                            in: RoundedRectangle(cornerRadius: 14, style: .continuous))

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
                    VStack(alignment: .leading, spacing: 4) {
                        Text(memory.content)
                            .textSelection(.enabled)
                        Text(memory.source.displayLabel)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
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
