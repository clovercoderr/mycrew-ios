import CrewKit
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

/// Two lines with the buttons below; in a bot's chat one line with the buttons beside it.
struct Composer: View {
    @ObservedObject var chat: ChatModel
    var bot: Bot?
    let jump: (Quote) -> Void
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @FocusState private var isTyping: Bool

    private var prompt: Text {
        if let bot { return Text("Message \(bot.name)…") }
        if chat.quote == nil { return Dictation.isPossible ? Text("Send a message, or tap the mic for voice") : Text("Send a message") }
        return Text("Message \("Kiro Crew")…")
    }

    private var radius: CGFloat { bot == nil ? Radius.card : Radius.line }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let quote = chat.quote {
                ComposerQuote(quote: quote) { jump(quote) } remove: { withAnimation(Motion.leave) { chat.quote = nil } }
                    .zoomPadding(.horizontal, 12).zoomPadding(.top, 10)
                    .transition(.opacity)
            }
            FileStrip(files: chat.files, remove: chat.remove, retry: chat.upload).zoomPadding(.horizontal, 12)
            if bot == nil {
                field.zoomFrame(minHeight: 38, alignment: .top).zoomPadding(.horizontal, 16).zoomPadding(.top, 12)
                HStack(spacing: 0) { AttachButton(add: chat.take); Spacer(minLength: 0); buttons }.zoomPadding(.horizontal, 4).zoomPadding(.bottom, 2)
            } else {
                HStack(alignment: .bottom, spacing: 0) { AttachButton(add: chat.take); field.zoomPadding(.vertical, 12); buttons }.zoomPadding(.horizontal, 1).zoomPadding(.vertical, 1)
            }
        }
        .zoomFrame(minHeight: bot == nil ? 96 : 46, alignment: .bottom)
        // A tap anywhere on it starts typing, not only on the words.
        .background { Color.clear.contentShape(.rect).onTapGesture { isTyping = true } }
        .glass(.rect(cornerRadius: radius))
        .overlay { if isTyping { RoundedRectangle(cornerRadius: radius).strokeBorder(theme.accent).allowsHitTesting(false) } }
        .zoomPadding(.bottom, isTyping ? 6 : 0)
    }

    private var field: some View {
        TextField(text: $chat.draft, prompt: prompt.foregroundStyle(theme.mutedOnGlass), axis: .vertical) { prompt }
            .style(.body)
            .foregroundStyle(theme.text)
            .lineLimit(1...6)
            .focused($isTyping)
            // Only a hardware keyboard gets here; the touch keyboard's Return adds a line.
            .onKeyPress(keys: [.return], phases: .down) { press in
                if press.modifiers.contains(.shift) || press.modifiers.contains(.option) { return .ignored }
                chat.send()
                return .handled
            }
            .onChange(of: chat.wantsTyping) { isTyping = true }
            .onChange(of: chat.quote) { if chat.quote != nil { isTyping = true } }
            .accessibilityIdentifier("composer")
    }

    @ViewBuilder private var buttons: some View {
        if Dictation.isPossible { DictateButton(chat: chat) }
        if chat.timeline.isRunning {
            if chat.timeline.isStopping { ProgressView().tint(theme.muted).zoomFrame(width: Size.tap, height: Size.tap).accessibilityLabel("Stopping") } else {
                Button { chat.stop() } label: { RoundedRectangle(cornerRadius: 2).fill(theme.danger).zoomFrame(width: 15, height: 15) }
                    .buttonStyle(IconButton())
                    .disabled(!app.canAct)
                    .accessibilityLabel("Stop reply")
            }
        }
        if !chat.timeline.isRunning || chat.hasContent {
            Button { chat.send() } label: {
                Group { if chat.isStarting { ProgressView().controlSize(.small).tint(theme.accentFg) } else { Icon("arrow-up", 18).foregroundStyle(theme.accentFg) } }
                    .zoomFrame(width: 32, height: 32)
                    .background(theme.accent, in: .circle)
            }
            .buttonStyle(IconButton())
            .disabled(!chat.canSend || !app.canAct || chat.isStarting)
            .accessibilityLabel("Send")
        }
    }
}

/// Photo, camera or file, from the system's own pickers.
struct AttachButton: View {
    let add: ([PendingFile]) -> Void
    @Environment(\.theme) private var theme
    @ViewState private var picksPhotos = false
    @ViewState private var picksFiles = false
    @ViewState private var takesPhoto = false
    @ViewState private var photos: [PhotosPickerItem] = []
    @ViewState private var problem: LocalizedStringKey?

    /// shortcut: files are held in memory, stream them from disk if somebody needs more than this
    private static let limit = 50_000_000

    var body: some View {
        Menu {
            Button("Choose photo", systemImage: "photo") { picksPhotos = true }
            if UIImagePickerController.isSourceTypeAvailable(.camera) { Button("Take photo", systemImage: "camera") { takesPhoto = true } }
            Button("Choose file", systemImage: "doc") { picksFiles = true }
        } label: { Icon("plus", 18).foregroundStyle(theme.mutedOnGlass).zoomFrame(width: Size.tap, height: Size.tap).contentShape(.rect) }
        .menuStyle(.button)
        .buttonStyle(IconButton())
        .accessibilityLabel("Add photo or file")
        .photosPicker(isPresented: $picksPhotos, selection: $photos, maxSelectionCount: 5, matching: .images)
        .onChange(of: photos) {
            let chosen = photos
            photos = []
            if !chosen.isEmpty { Task { await take(chosen) } }
        }
        .fileImporter(isPresented: $picksFiles, allowedContentTypes: [.item], allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { take(urls) }
        }
        .fullScreenCover(isPresented: $takesPhoto) {
            CameraPicker { data in
                takesPhoto = false
                if let file = data.flatMap(PendingFile.init(photo:)) { add([file]) }
            }
            .ignoresSafeArea()
        }
        .alert("The file couldn't be added", isPresented: Binding { problem != nil } set: { if !$0 { problem = nil } }) {
            Button("OK") {}
        } message: { if let problem { Text(problem) } }
    }

    private func take(_ items: [PhotosPickerItem]) async {
        for item in items {
            if let data = try? await item.loadTransferable(type: Data.self), let file = PendingFile(photo: data) { add([file]) } else { problem = "The photo couldn't be read." }
        }
    }

    private func take(_ urls: [URL]) {
        for url in urls {
            let isScoped = url.startAccessingSecurityScopedResource()
            defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
            guard (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 <= Self.limit else { problem = "Files can be up to 50 MB."; continue }
            guard let data = try? Data(contentsOf: url) else { problem = "The file couldn't be read."; continue }
            add([PendingFile(name: url.lastPathComponent, data: data)])
        }
    }
}

private struct CameraPicker: UIViewControllerRepresentable {
    let done: (Data?) -> Void

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (Data?) -> Void
        init(done: @escaping (Data?) -> Void) { self.done = done }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done((info[.originalImage] as? UIImage)?.jpegData(compressionQuality: 0.95))
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
}

/// The files of the next message, each with its own state.
struct FileStrip: View {
    let files: [PendingFile]
    let remove: (PendingFile) -> Void
    var retry: ((PendingFile) -> Void)?

    @Environment(\.theme) private var theme

    var body: some View {
        if !files.isEmpty {
            ScrollView(.horizontal) { HStack(spacing: 12) { ForEach(files) { tile($0) } }.zoomPadding(.top, 12) }.scrollIndicators(.hidden)
        }
    }

    private func tile(_ file: PendingFile) -> some View {
        VStack(spacing: 2) {
            ZStack {
                theme.bgHover
                if let image = file.thumbnail { Image(uiImage: image).resizable().scaledToFill() } else { Image(systemName: "doc").foregroundStyle(theme.muted) }
                if file.state == .uploading { ProgressView().zoomPadding(8).background(theme.bgElevated, in: .circle) }
                if file.state == .failed { Icon("circle-alert", 20).foregroundStyle(theme.danger).zoomPadding(6).background(theme.bgElevated, in: .circle) }
            }
            .zoomFrame(width: Size.thumbnail, height: Size.thumbnail)
            .clipShape(.rect(cornerRadius: Radius.small))
            if file.state == .failed, let retry {
                Button("Retry") { retry(file) }.buttonStyle(CrewButton(.text))
            } else {
                Text(verbatim: file.name).style(.row).foregroundStyle(theme.mutedOnGlass).lineLimit(1).truncationMode(.middle).zoomFrame(width: Size.thumbnail)
            }
        }
        .overlay(alignment: .topTrailing) {
            Button { remove(file) } label: {
                Icon("x", 12).foregroundStyle(theme.text).zoomPadding(4).background(theme.bgElevated, in: .circle).overlay { Circle().strokeBorder(theme.border) }
            }
            .buttonStyle(IconButton())
            .zoomOffset(x: 16, y: -16)
            .accessibilityLabel("Remove \(file.name)")
        }
    }
}
