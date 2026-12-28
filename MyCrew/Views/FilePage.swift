import CrewKit
import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// A file from the Mac. A link in it opens the next file on top.
struct FilePage: View {
    /// Over the whole screen, inside the panel, or over the panel of an iPhone.
    enum Place { case cover, panel, phone }

    let first: FilePath
    var place = Place.cover
    @ViewState private var files: [FilePath] = []
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss
    @Environment(\.theme) private var theme

    var body: some View {
        let file = files.last ?? first
        FileView(file: file, place: place, isFirst: files.isEmpty, back: back)
            .id("\(files.count) \(file.path)")
            .environment(\.openURL, OpenURLAction { url in
                guard let next = FilePath(url: url) else { return url.mayOpen ? .systemAction : .discarded }
                files.append(next.resolved(in: file.folder))
                return .handled
            })
            .environment(\.pictureFolder, file.folder)
            .background { if place == .panel { theme.bg } else { theme.bg.ignoresSafeArea() } }
            .overlay(alignment: .leading) {
                if place == .phone {
                    Color.clear.contentShape(.rect).zoomFrame(width: 16).accessibilityHidden(true)
                        .gesture(DragGesture(minimumDistance: 12).onEnded { if $0.predictedEndTranslation.width > 100 { back() } })
                }
            }
            .accessibilityAction(.escape, back)
    }

    private func back() {
        if !files.isEmpty { files.removeLast() } else if place == .cover { dismiss() } else {
            withAnimation(place == .phone ? Motion.drawer : Motion.step) { app.shownFile = nil }
        }
    }
}

private struct FileView: View {
    let file: FilePath
    let place: FilePage.Place
    let isFirst: Bool
    let back: () -> Void
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.zoom) private var zoom
    @Environment(\.dynamicTypeSize) private var typeSize
    @ViewState private var state = Phase.loading
    /// The file on this device, under its own name, for sharing and Quick Look.
    @ViewState private var copy: URL?

    private enum Phase {
        case loading
        case text(String, isMarkdown: Bool, note: Text?)
        case picture(UIImage), other(URL), noPreview
        case trouble(LocalizedStringKey, canRetry: Bool)
    }

    var body: some View {
        VStack(spacing: 0) {
            if place == .panel {
                PanelBar(back: isFirst ? "Files" : "Back", spokenBack: isFirst ? "Back to Files" : "Back", act: back) {
                    Text(verbatim: file.name).style(.rowTitle).foregroundStyle(theme.textStrong).lineLimit(1).truncationMode(.middle)
                        .zoomPadding(.leading, 4)
                        .zoomFrame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                    if let copy { ShareLink(item: copy) { Icon("share", 16).foregroundStyle(theme.muted) }.buttonStyle(IconButton()).accessibilityLabel("Share") }
                }
            } else {
                HStack(spacing: 8) {
                    if place == .cover, isFirst { FloatingButton("Close", "x", act: back) } else { FloatingButton(isFirst ? "Back to Files" : "Back", "chevron-left", act: back) }
                    TitleCapsule(title: Text(verbatim: file.name))
                    Spacer(minLength: 0)
                    if let copy {
                        ShareLink(item: copy) { Icon("share", 18).foregroundStyle(theme.textStrong).zoomFrame(width: Size.tap, height: Size.tap).contentShape(.circle) }
                            .buttonStyle(.plain)
                            .glass(.circle, isInteractive: true)
                            .accessibilityLabel("Share")
                    }
                }
                .zoomPadding(12)
            }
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
        case .noPreview:
            VStack(spacing: 6) {
                Icon("file-text", 24).foregroundStyle(theme.muted).zoomPadding(.bottom, 6)
                Text(verbatim: file.name).style(.panelTitle).foregroundStyle(theme.textStrong)
                Text("No preview for this file").style(.panelText).foregroundStyle(theme.muted)
                if let copy { ShareLink(item: copy) { Text("Share") }.buttonStyle(CrewButton(.quiet)).zoomPadding(.top, 8).accessibilityIdentifier("share instead") }
            }
            .multilineTextAlignment(.center)
            .zoomPadding(24)
        case .text(let text, let isMarkdown, let note):
            VStack(spacing: 0) {
                if let note { note.style(.note).foregroundStyle(theme.muted).zoomPadding(.horizontal, Size.chatEdge).zoomPadding(.vertical, 8) }
                if isMarkdown {
                    ScrollView {
                        MarkdownText(text: text)
                            .textSelection(.enabled)
                            .zoomPadding(.horizontal, Size.chatEdge).zoomPadding(.vertical, place == .panel ? 14 : 8)
                            .zoomFrame(maxWidth: Size.reading).zoomFrame(maxWidth: .infinity)
                    }
                } else {
                    // Drawn again when the text gets another size or colour.
                    TextFileView(text: text, line: file.line).id("\(zoom) \(typeSize) \(theme.isDark)").ignoresSafeArea(edges: .bottom)
                }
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
            if file.kind == .picture, let image = UIImage(data: data) { state = .picture(image) } else { // iOS takes archives for something it can show, and then shows an empty page.
                let isArchive = UTType(filenameExtension: url.pathExtension)?.conforms(to: .archive) == true
                state = !isArchive && QLPreviewController.canPreview(url as NSURL) ? .other(url) : .noPreview }
        }
    }

    private func save(_ data: Data) -> URL? {
        let folder = Store.previews.appending(path: UUID().uuidString), target = folder.appending(path: file.name)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (try? data.write(to: target, options: .completeFileProtection)) == nil ? nil : target
    }
}

// MARK: Views from UIKit

/// Code and plain text with line numbers. Long lines go on sideways, the numbers stay.
/// A text view stays quick with long files and can be searched.
private struct TextFileView: UIViewRepresentable {
    let text: String
    let line: Int?
    @Environment(\.theme) private var theme
    @ScaledMetric(relativeTo: .footnote) private var standard: CGFloat = 12
    @Environment(\.zoom) private var zoom

    func makeUIView(context: Context) -> Page { Page(text, line: line, size: standard * zoom, theme: theme) }
    func updateUIView(_ view: Page, context: Context) {}

    final class Page: UIView, UITextViewDelegate {
        private let sideways = UIScrollView(), code = UITextView(usingTextLayoutManager: false), numbers = Numbers()
        private let wanted: CGFloat
        private var target: NSRange?

        init(_ text: String, line: Int?, size: CGFloat, theme: Palette) {
            let font = TextStyle.code.uiFont(size), height = (size * 20 / 12).rounded()
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            let longest = lines.max { $0.utf8.count < $1.utf8.count } ?? ""
            // shortcut: a line this long is a packed file nobody reads, and one endless text line is slow. It wraps, without numbers.
            let wraps = longest.utf8.count > 2000
            wanted = wraps ? 0 : ceil((String(longest).replacing("\t", with: "    ") as NSString).size(withAttributes: [.font: font]).width) + 40
            super.init(frame: .zero)

            let paragraph = NSMutableParagraphStyle()
            paragraph.lineSpacing = max(height - font.lineHeight, 0)
            paragraph.defaultTabInterval = ("    " as NSString).size(withAttributes: [.font: font]).width
            paragraph.tabStops = []
            let whole = NSMutableAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: UIColor(theme.text), .paragraphStyle: paragraph])
            if let line, let range = Self.range(of: line, in: text) {
                whole.addAttribute(.backgroundColor, value: UIColor(theme.accentSubtle), range: range)
                target = range
            }
            (code.isEditable, code.backgroundColor, code.isFindInteractionEnabled, code.delegate) = (false, .clear, true, self)
            code.textContainerInset = UIEdgeInsets(top: 8, left: wraps ? 11 : 5, bottom: 40, right: 11)
            code.accessibilityIdentifier = "file text"
            code.attributedText = whole
            sideways.addSubview(code)
            sideways.contentInsetAdjustmentBehavior = .never
            sideways.isDirectionalLockEnabled = true
            addSubview(sideways)
            guard !wraps else { return }
            (numbers.count, numbers.font, numbers.height, numbers.color) = (lines.count, font, height, UIColor(theme.muted))
            (numbers.backgroundColor, numbers.isAccessibilityElement) = (.clear, false)
            numbers.frame.size.width = ("\(max(lines.count, 99))" as NSString).size(withAttributes: [.font: font]).width + 20
            addSubview(numbers)
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            let left = numbers.frame.width
            numbers.frame = CGRect(x: 0, y: 0, width: left, height: bounds.height)
            sideways.frame = CGRect(x: left, y: 0, width: max(bounds.width - left, 0), height: bounds.height)
            code.frame = CGRect(x: 0, y: 0, width: max(wanted, sideways.bounds.width), height: bounds.height)
            sideways.contentSize = code.frame.size
            // The numbers stand where the text view really puts its lines.
            if numbers.count > 2, code.textStorage.length > 1, let second = Self.range(of: 2, in: code.text) {
                func top(_ letter: Int) -> CGFloat { code.layoutManager.lineFragmentRect(forGlyphAt: code.layoutManager.glyphIndexForCharacter(at: letter), effectiveRange: nil).minY }
                numbers.height = top(second.location) - top(0)
            }
            guard let target, bounds.height > 0 else { return }
            self.target = nil
            Task {
                code.scrollRangeToVisible(NSRange(location: min(target.location + 600, code.textStorage.length), length: 0))
                code.scrollRangeToVisible(target)
            }
        }

        func scrollViewDidScroll(_ view: UIScrollView) {
            numbers.top = 8 - code.contentOffset.y
            numbers.setNeedsDisplay()
        }

        private static func range(of line: Int, in text: String) -> NSRange? {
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

    /// Only the numbers on screen are drawn.
    final class Numbers: UIView {
        var count = 0, font = UIFont.systemFont(ofSize: 12), height: CGFloat = 20, color = UIColor.gray, top: CGFloat = 8

        override init(frame: CGRect) {
            super.init(frame: frame)
            contentMode = .redraw
        }

        required init?(coder: NSCoder) { nil }

        override func draw(_ rect: CGRect) {
            let first = max(Int(-top / height), 0), last = min(first + Int(bounds.height / height) + 2, count)
            guard first < last else { return }
            for line in first..<last {
                let text = "\(line + 1)" as NSString, look: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                let size = text.size(withAttributes: look)
                text.draw(at: CGPoint(x: bounds.width - 10 - size.width, y: top + CGFloat(line) * height), withAttributes: look)
            }
        }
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
