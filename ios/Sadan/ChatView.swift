import SwiftUI
import UniformTypeIdentifiers
import UIKit
import PhotosUI
import PDFKit
import ImageIO

struct ChatView: View {
    @EnvironmentObject private var store: ConversationStore
    @State private var showingMemories = false
    @State private var showingImporter = false
    @State private var shareArchive: ShareableArchive?

    var body: some View {
        NavigationStack {
            ZStack {
                ZStack {
                    LinearGradient(colors: [Color(red: 0.035, green: 0.025, blue: 0.075), Color(red: 0.075, green: 0.035, blue: 0.14), Color(red: 0.025, green: 0.022, blue: 0.055)], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Circle().fill(Color.purple.opacity(0.20)).frame(width: 280, height: 280).blur(radius: 95).offset(x: 130, y: -250)
                    Circle().fill(Color.indigo.opacity(0.16)).frame(width: 260, height: 260).blur(radius: 100).offset(x: -150, y: 280)
                }
                .ignoresSafeArea()

                ConversationMessagesView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .toolbar(.hidden, for: .navigationBar)
            .preferredColorScheme(.dark)
            .safeAreaInset(edge: .top, spacing: 0) {
                ChatHeaderView(
                    onSettings: { showingMemories = true },
                    onImport: { showingImporter = true },
                    onExport: exportArchive
                )
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                ChatComposerView(
                    onImport: { showingImporter = true },
                    onOpenMemories: { showingMemories = true }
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
            .sheet(item: $shareArchive) { archive in
                ShareSheet(items: [archive.url])
            }
            .background {
                ZStack {
                        Color(red: 0.035, green: 0.025, blue: 0.075)
                        LinearGradient(colors: [Color.purple.opacity(0.10), .clear], startPoint: .top, endPoint: .bottom)
                    }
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
    let onImport: () -> Void
    let onExport: () -> Void

    var body: some View {
        ZStack {
            VStack(spacing: 2) {
                Text("Sadan").font(.system(size: 21, weight: .semibold, design: .rounded)).tracking(-0.45).foregroundStyle(.white)
                Text("与你在一起").font(.system(size: 10, weight: .medium)).tracking(1.8).foregroundStyle(Color.white.opacity(0.48))
            }
            .frame(maxWidth: .infinity)

            HStack {
                Button(action: onSettings) {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .background(Color.white.opacity(0.075), in: Circle())
                        .overlay(Circle().stroke(Color.white.opacity(0.08), lineWidth: 0.8))
                        .contentShape(Circle())
                }
                .buttonStyle(SoftPressButtonStyle())
                .accessibilityLabel("打开记忆与设置")

                Spacer(minLength: 0)

                Menu {
                    Button(action: onImport) {
                        Label("导入备份", systemImage: "square.and.arrow.down")
                    }
                    Button(action: onExport) {
                        Label("导出备份", systemImage: "square.and.arrow.up")
                    }
                    Button(action: onSettings) {
                        Label("记忆与设置", systemImage: "brain")
                    }
                } label: {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(.primary)
                        .frame(width: 44, height: 44)
                        .background(Color.white.opacity(0.075), in: Circle())
                        .overlay(Circle().stroke(Color.white.opacity(0.08), lineWidth: 0.8))
                        .contentShape(Circle())
                }
                .buttonStyle(SoftPressButtonStyle())
                .accessibilityLabel("更多选项")
            }
        }
        .padding(.horizontal, 16)
        .frame(height: 60)
        .background {
            Rectangle().fill(.ultraThinMaterial)
                .overlay(Color(red: 0.045, green: 0.028, blue: 0.09).opacity(0.84))
                .ignoresSafeArea(edges: .top)
        }
        .overlay(alignment: .bottom) {
            Rectangle()
                .fill(Color.white.opacity(0.07))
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
        VStack(spacing: 14) {
            Spacer()
            ZStack {
                Circle().fill(Color.purple.opacity(0.16)).frame(width: 118, height: 118).blur(radius: 18)
                Circle().fill(LinearGradient(colors: [Color(red: 0.55, green: 0.34, blue: 0.95), Color(red: 0.25, green: 0.12, blue: 0.55)], startPoint: .topLeading, endPoint: .bottomTrailing))
                    .frame(width: 76, height: 76).overlay(Circle().stroke(Color.white.opacity(0.24), lineWidth: 1)).shadow(color: Color.purple.opacity(0.35), radius: 24, y: 8)
                Text("S").font(.system(size: 38, weight: .medium, design: .rounded)).foregroundStyle(.white.opacity(0.96))
            }
            Text("我在。").font(.system(size: 25, weight: .semibold, design: .rounded)).foregroundStyle(.white)
            Text("想说什么，就告诉我。").font(.system(size: 14)).foregroundStyle(Color.white.opacity(0.52))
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
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(isUser ? .white : Color.white.opacity(0.92))
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(isUser ? 12 : 0)
                .background {
                    if isUser {
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .fill(LinearGradient(colors: [Color(red: 0.34, green: 0.22, blue: 0.66).opacity(0.96), Color(red: 0.20, green: 0.12, blue: 0.43).opacity(0.98)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.10), lineWidth: 0.7))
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
        HStack(spacing: 7) {
            if store.isAnalyzingImage {
                if let progress = store.imageAnalysisProgress {
                    ProgressView(value: progress)
                        .tint(.white.opacity(0.85))
                        .frame(width: 54)
                    Text("\(Int((progress * 100).rounded()))%")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.white.opacity(0.82))
                } else {
                    ProgressView()
                        .tint(.white.opacity(0.85))
                        .scaleEffect(0.78)
                }
                Text(store.imageAnalysisStatus.isEmpty ? "正在分析图片……" : store.imageAnalysisStatus)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.82))
                    .lineLimit(2)
            } else {
                Text(store.notice)
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.76))
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 18)
        .padding(.top, 4)
        .padding(.bottom, 4)
    }
}

private struct ChatComposerView: View {
    @EnvironmentObject private var store: ConversationStore
    let onImport: () -> Void
    let onOpenMemories: () -> Void
    @State private var showingPhotoPicker = false
    @State private var showingDocumentPicker = false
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
        HStack(alignment: .bottom, spacing: 10) {
            Menu {
                Button {
                    showingPhotoPicker = true
                } label: {
                    Label("选择照片", systemImage: "photo")
                }
                Button {
                    showingDocumentPicker = true
                } label: {
                    Label("选择文件", systemImage: "doc")
                }
                Divider()
                Button(action: onImport) {
                    Label("导入备份", systemImage: "square.and.arrow.down")
                }
                Button(action: onOpenMemories) {
                    Label("管理记忆", systemImage: "brain")
                }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 22, weight: .regular))
                    .foregroundStyle(.primary)
                    .frame(width: 44, height: 44)
                    .contentShape(Circle())
            }
            .buttonStyle(SoftPressButtonStyle())
            .disabled(isAnalyzingImage || store.isGenerating)
            .accessibilityLabel("添加功能")

            TextField("发消息给 Sadan", text: $store.draft, axis: .vertical)
                .font(.system(size: 17, weight: .regular))
                .lineSpacing(3)
                .lineLimit(1...6)
                .submitLabel(.send)
                .onSubmit(sendMessage)
                .disabled(isAnalyzingImage || store.isGenerating)
                .accessibilityLabel("发送给 Sadan 的消息")
                .tint(Color(red: 0.0, green: 47.0 / 255.0, blue: 167.0 / 255.0))
                .frame(minHeight: 44, alignment: .center)
                .padding(.vertical, 7)

            Button(action: sendOrStop) {
                Group {
                    if isAnalyzingImage {
                        Image(systemName: "stop.fill")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                    } else {
                        Image(systemName: store.isGenerating ? "stop.fill" : "arrow.up")
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 44, height: 44)
                .background(
                    LinearGradient(colors: [Color(red: 0.58, green: 0.42, blue: 0.98), Color(red: 0.36, green: 0.22, blue: 0.78)], startPoint: .topLeading, endPoint: .bottomTrailing)
                        .opacity(sendIsDisabled ? 0.42 : 1),
                    in: Circle()
                )
                .contentShape(Circle())
            }
            .accessibilityLabel(isAnalyzingImage ? "取消图片分析" : (store.isGenerating ? "停止生成" : "发送消息"))
            .buttonStyle(SoftPressButtonStyle())
            .disabled(store.generationState == .stopping || sendIsDisabled)
            .frame(width: 44, height: 44)
        }
        .padding(.leading, 8)
        .padding(.trailing, 7)
        .padding(.vertical, 6)
        .background {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color.white.opacity(0.075))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(Color.white.opacity(0.09), lineWidth: 0.8)
        }
        .animation(.spring(response: 0.28, dampingFraction: 0.86), value: store.draft.isEmpty)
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
                .background(Color(red: 0.10, green: 0.07, blue: 0.17), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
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
                    // A newer photo selection superseded this load.
                    if photoSelectionID == selectionID { isLoadingPhoto = false }
                } catch {
                    guard photoSelectionID == selectionID else { return }
                    isLoadingPhoto = false
                    attachmentNotice = "图片暂时无法读取：\(error.localizedDescription)"
                }
            }
        }
        .fileImporter(
            isPresented: $showingDocumentPicker,
            allowedContentTypes: [.plainText, .pdf],
            allowsMultipleSelection: false
        ) { result in
            importTextDocument(result)
        }
        .alert("附件提示", isPresented: Binding(
            get: { attachmentNotice != nil },
            set: { if !$0 { attachmentNotice = nil } }
        )) {
            Button("好", role: .cancel) { attachmentNotice = nil }
        } message: {
            Text(attachmentNotice ?? "")
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 7)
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
        isLoadingPhoto || (!store.isGenerating && !isAnalyzingImage && !hasDraft && selectedPhotoURL == nil)
    }

    private func importTextDocument(_ result: Result<[URL], Error>) {
        do {
            guard let url = try result.get().first else { return }
            let granted = url.startAccessingSecurityScopedResource()
            defer { if granted { url.stopAccessingSecurityScopedResource() } }

            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            let fileSize = (attributes[.size] as? NSNumber)?.intValue ?? 0
            guard fileSize > 0, fileSize <= 12 * 1_024 * 1_024 else {
                throw NSError(domain: "SadanAttachment", code: 4, userInfo: [NSLocalizedDescriptionKey: "文件为空或超过 12 MB，暂不支持导入。"])
            }

            let extracted: String
            if url.pathExtension.lowercased() == "pdf" {
                guard let document = PDFDocument(url: url) else {
                    throw NSError(domain: "SadanAttachment", code: 1, userInfo: [NSLocalizedDescriptionKey: "无法读取这个 PDF 文件。"])
                }
                guard document.pageCount <= 200 else {
                    throw NSError(domain: "SadanAttachment", code: 5, userInfo: [NSLocalizedDescriptionKey: "PDF 超过 200 页，请先拆分文件。"])
                }
                var pageText: [String] = []
                var extractedCharacters = 0
                for pageIndex in 0..<document.pageCount {
                    guard let text = document.page(at: pageIndex)?.string else { continue }
                    extractedCharacters += text.count
                    guard extractedCharacters <= 12_000 else {
                        throw NSError(domain: "SadanAttachment", code: 3, userInfo: [NSLocalizedDescriptionKey: "文件文字超过 12,000 字，请先精简文件。"])
                    }
                    pageText.append(text)
                }
                extracted = pageText.joined(separator: "\n")
            } else {
                extracted = try String(contentsOf: url, encoding: .utf8)
            }

            guard !extracted.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw NSError(domain: "SadanAttachment", code: 2, userInfo: [NSLocalizedDescriptionKey: "文件中没有可读取的文字。"])
            }
            guard extracted.count <= 12000 else {
                throw NSError(domain: "SadanAttachment", code: 3, userInfo: [NSLocalizedDescriptionKey: "文件文字超过 12,000 字，请先精简文件。"])
            }
            store.draft += (store.draft.isEmpty ? "" : "\n\n") + "请阅读并分析以下文件内容：\n\(extracted)"
        } catch {
            attachmentNotice = error.localizedDescription
        }
    }

    private func sendMessage() {
        guard !store.isGenerating, !isAnalyzingImage, !isLoadingPhoto,
              hasDraft || selectedPhotoURL != nil else { return }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()

        guard let imageURL = selectedPhotoURL else {
            store.send()
            return
        }

        isAnalyzingImage = true
        let question = store.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        imageAnalysisTask = Task {
            defer {
                isAnalyzingImage = false
                imageAnalysisTask = nil
            }
            do {
                let analysis = try await store.analyzeImage(at: imageURL, question: question)
                try Task.checkCancellation()
                let userQuestion = question.isEmpty ? "请描述这张图片。" : question
                store.draft = """
                我附带了一张图片。以下是 Sadan 在本机视觉模型对图片的分析：
                \(analysis)

                用户的问题：\(userQuestion)
                """
                selectedPhoto = nil
                selectedPhotoURL = nil
                selectedPhotoItem = nil
                try? FileManager.default.removeItem(at: imageURL)
                store.send()
            } catch is CancellationError {
                // Keep the selected image and draft so the user can retry.
            } catch {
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
