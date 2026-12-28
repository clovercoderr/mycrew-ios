import CrewKit
import SwiftUI

/// A picture shows itself; anything else shows its name. A tap opens it.
struct AttachmentView: View {
    let file: FilePath
    /// What the message calls it.
    var label = ""
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    @Environment(\.loadsPictures) private var loadsPictures
    @ViewState private var image: UIImage?
    @ViewState private var isLoading = false
    @ViewState private var hasFailed = false

    // shortcut: pictures are kept in memory only, add a disk cache if loading them again gets slow
    private static let cache = NSCache<NSString, UIImage>()

    var body: some View {
        Button { if let url = file.url { openURL(url) } } label: {
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .zoomFrame(maxWidth: image.size.width, maxHeight: Size.picture, alignment: .leading)
                    .clipShape(.rect(cornerRadius: Radius.message))
            } else {
                HStack(spacing: 8) {
                    if isLoading { ProgressView().controlSize(.small) } else { Image(systemName: hasFailed ? "exclamationmark.triangle" : file.kind == .picture ? "photo" : "doc").style(.small) }
                    Text(verbatim: name).style(.small).lineLimit(1).truncationMode(.middle)
                }
                .foregroundStyle(theme.text)
                .zoomPadding(.horizontal, 12)
                .zoomFrame(minHeight: Size.tap)
                .background(theme.bgElevated, in: .rect(cornerRadius: Radius.small))
                .overlay { RoundedRectangle(cornerRadius: Radius.small).strokeBorder(theme.border) }
            }
        }
        .buttonStyle(IconButton())
        .accessibilityLabel(Text(verbatim: name))
        .accessibilityIdentifier(image == nil ? "file" : "picture")
        .task(id: app.isConnected) {
            guard loadsPictures, file.path.hasPrefix("/"), file.kind == .picture, image == nil else { return }
            image = Self.cache.object(forKey: file.path as NSString)
            if image == nil { await load() }
        }
    }

    private var name: String { label.isEmpty ? file.name : label }

    private func load() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        do {
            image = UIImage(data: try await app.gateway.picture(at: file))
            hasFailed = image == nil
            if let image { Self.cache.setObject(image, forKey: file.path as NSString) }
        } catch is CancellationError {} catch {
            app.note(error)
            hasFailed = true
        }
    }
}

private struct LoadsPicturesKey: EnvironmentKey { static let defaultValue = true }

extension EnvironmentValues {
    /// Pictures in a message load by themselves; those named inside a file wait for a tap.
    var loadsPictures: Bool {
        get { self[LoadsPicturesKey.self] }
        set { self[LoadsPicturesKey.self] = newValue }
    }
}
