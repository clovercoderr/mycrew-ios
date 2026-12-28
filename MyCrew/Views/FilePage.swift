import CrewKit
import QuickLook
import SwiftUI

/// A file from the Mac over the whole screen. A link in it opens the next file on top.
struct FilePage: View {
    let first: FilePath
    @ViewState private var files: [FilePath] = []
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    var body: some View {
        let file = files.last ?? first
        FileView(file: file, isFirst: files.isEmpty) { if files.isEmpty { dismiss() } else { files.removeLast() } }
            .id("\(files.count) \(file.path)")
            .environment(\.openURL, OpenURLAction { url in
                guard let next = FilePath(url: url) else { return url.mayOpen ? .systemAction : .discarded }
                files.append(next.resolved(in: file.folder))
                return .handled
            })
            .environment(\.loadsPictures, false)
            .background(theme.bg.ignoresSafeArea())
    }
}

private struct FileView: View {
    let file: FilePath
    let isFirst: Bool
    let back: () -> Void
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.zoom) private var zoom
    @ViewState private var state = Phase.loading
    /// The file on this device, under its own name, for sharing and Quick Look.
    @ViewState private var copy: URL?

    private enum Phase {
        case loading
        case text(String, isMarkdown: Bool, note: Text?)
        case picture(UIImage), other(URL)
        case trouble(LocalizedStringKey, canRetry: Bool)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if isFirst { FloatingButton("Close", "x", act: back) } else { FloatingButton("Back", "chevron-left", act: back) }
                TitleCapsule(title: Text(verbatim: file.name))
                Spacer(minLength: 0)
                if let copy {
                    ShareLink(item: copy) {
                        Image(systemName: "square.and.arrow.up").font(.system(size: 17 * zoom, weight: .medium)).foregroundStyle(theme.textStrong)
                            .zoomFrame(width: Size.tap, height: Size.tap).contentShape(.circle)
                    }
                    .buttonStyle(.plain)
                    .glass(.circle, isInteractive: true)
                    .accessibilityLabel("Share")
                }
            }
            .zoomPadding(12)
            content.zoomFrame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task { await load() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("file page")
    }

    @ViewBuilder private var content: some View {
        switch state {
        case .loading: ProgressView()
        case .trouble(let sentence, let canRetry):
            Hint(title: sentence, action: canRetry ? "Try again" : nil) { Task { await load() } }
        case .picture(let image): ZoomView(image: image).ignoresSafeArea(edges: .bottom).accessibilityLabel(Text(verbatim: file.name))
        case .other(let url): QuickLookView(url: url).ignoresSafeArea(edges: .bottom)
        case .text(let text, let isMarkdown, let note):
            VStack(spacing: 0) {
                if let note { note.style(.note).foregroundStyle(theme.muted).zoomPadding(.horizontal, Size.chatEdge).zoomPadding(.bottom, 8) }
                if isMarkdown {
                    ScrollView {
                        MarkdownText(text: text)
                            .textSelection(.enabled)
                            .zoomPadding(.horizontal, Size.chatEdge).zoomPadding(.vertical, 8)
                            .zoomFrame(maxWidth: Size.reading).zoomFrame(maxWidth: .infinity)
                    }
                } else { TextFileView(text: text, line: file.line).ignoresSafeArea(edges: .bottom) }
            }
        }
    }

    private func load() async {
        state = .loading
        do {
            let (kind, file) = try await app.gateway.kind(of: file)
            switch kind {
            case .folder: state = .trouble("This is a folder. Open it on your Mac.", canRetry: false)
            // The Mac gives the same answer for both.
            case .missing: state = .trouble("This file no longer exists, or your Mac keeps it private.", canRetry: false)
            case .file: try await show(file)
            }
        } catch is CancellationError {} catch CrewError.refused(let status, _, _) where [403, 404].contains(status) {
            state = .trouble(status == 404 ? "This file no longer exists, or your Mac keeps it private." : "Your Mac doesn't allow opening this file here.", canRetry: false)
        } catch {
            app.note(error)
            state = .trouble("The file couldn't be loaded", canRetry: true)
        }
    }

    private func show(_ file: FilePath) async throws {
        switch file.kind {
        case .markdown, .text:
            guard let found = try await app.gateway.text(of: file) else { fallthrough }
            copy = save(Data(found.text.utf8))
            let note = found.isPartial ? Text("Only the beginning. The whole file is on your Mac.") : found.isRedacted ? Text("Your Mac hid passwords and keys in this file.") : nil
            state = .text(found.text, isMarkdown: file.kind == .markdown, note: note)
        case .picture, .document, .other:
            let data = file.kind == .picture || file.kind == .document ? try await app.gateway.picture(at: file) : try await app.gateway.original(of: file)
            guard let url = save(data) else { throw CocoaError(.fileWriteUnknown) }
            copy = url
            if file.kind == .picture, let image = UIImage(data: data) { state = .picture(image) } else { state = .other(url) }
        }
    }

    private func save(_ data: Data) -> URL? {
        let folder = Store.previews.appending(path: UUID().uuidString), target = folder.appending(path: file.name)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (try? data.write(to: target, options: .completeFileProtection)) == nil ? nil : target
    }
}

// MARK: Views from UIKit

/// Code and plain text. A text view stays quick with long files and can be searched.
private struct TextFileView: UIViewRepresentable {
    let text: String
    let line: Int?
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .footnote) private var standard: CGFloat = 12
    @Environment(\.zoom) private var zoom
    private var size: CGFloat { standard * zoom }

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        (view.isEditable, view.backgroundColor, view.isFindInteractionEnabled) = (false, .clear, true)
        view.textContainerInset = UIEdgeInsets(top: 8, left: 11, bottom: 40, right: 11)
        view.accessibilityIdentifier = "file text"
        let lines = NSMutableParagraphStyle()
        lines.lineSpacing = 4
        // A line that wraps is set in, so the next line of code can be told apart.
        lines.headIndent = size * 1.2
        let whole = NSMutableAttributedString(string: text, attributes: [.font: TextStyle.code.uiFont(size), .foregroundColor: UIColor(theme.text), .paragraphStyle: lines])
        var place: NSRange?
        if let line, let range = Self.range(of: line, in: text) {
            whole.addAttribute(.backgroundColor, value: UIColor(theme.accentSubtle), range: range)
            place = range
        }
        view.attributedText = whole
        if let place { Task { view.scrollRangeToVisible(NSRange(location: min(place.location + 600, whole.length), length: 0)); view.scrollRangeToVisible(place) } }
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {}

    static func range(of line: Int, in text: String) -> NSRange? {
        let all = text as NSString
        var start = 0
        for _ in 1..<max(line, 1) {
            let end = NSMaxRange(all.lineRange(for: NSRange(location: start, length: 0)))
            guard end > start, end < all.length else { return nil }
            start = end
        }
        return all.lineRange(for: NSRange(location: start, length: 0))
    }
}

/// Pinch or double tap to see more of a picture.
private struct ZoomView: UIViewRepresentable {
    let image: UIImage

    final class Scroller: UIScrollView, UIScrollViewDelegate {
        let picture = UIImageView()
        private var lastSize = CGSize.zero

        init(_ image: UIImage) {
            super.init(frame: .zero)
            picture.image = image
            picture.isAccessibilityElement = true
            picture.accessibilityIdentifier = "whole picture"
            picture.accessibilityTraits = .image
            addSubview(picture)
            (delegate, contentInsetAdjustmentBehavior) = (self, .never)
            (showsVerticalScrollIndicator, showsHorizontalScrollIndicator) = (false, false)
            let twice = UITapGestureRecognizer(target: self, action: #selector(magnify))
            twice.numberOfTapsRequired = 2
            addGestureRecognizer(twice)
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard let size = picture.image?.size, size.width > 0, size.height > 0, bounds.width > 0 else { return }
            if bounds.size != lastSize {
                lastSize = bounds.size
                zoomScale = 1
                // Whole at first, but a small picture is not blown up.
                let scale = min(bounds.width / size.width, bounds.height / size.height, 1)
                picture.frame = CGRect(x: 0, y: 0, width: size.width * scale, height: size.height * scale)
                contentSize = picture.frame.size
                maximumZoomScale = max(4, 2 / scale)
            }
            contentInset = UIEdgeInsets(top: max(0, (bounds.height - contentSize.height) / 2), left: max(0, (bounds.width - contentSize.width) / 2), bottom: 0, right: 0)
        }

        func viewForZooming(in scrollView: UIScrollView) -> UIView? { picture }

        @objc private func magnify(_ tap: UITapGestureRecognizer) {
            if zoomScale > 1 { return setZoomScale(1, animated: true) }
            let place = tap.location(in: picture), size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
            zoom(to: CGRect(x: place.x - size.width / 2, y: place.y - size.height / 2, width: size.width, height: size.height), animated: true)
        }
    }

    func makeUIView(context: Context) -> Scroller { Scroller(image) }
    func updateUIView(_ view: Scroller, context: Context) {}
}

/// Whatever iOS itself can show. For the rest it shows name and size.
private struct QuickLookView: UIViewControllerRepresentable {
    let url: URL

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem { url as NSURL }
    }

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let page = QLPreviewController()
        page.dataSource = context.coordinator
        return page
    }

    func updateUIViewController(_ page: QLPreviewController, context: Context) {}
}
