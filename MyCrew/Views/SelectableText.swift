import SwiftUI
import UIKit

extension URL {
    /// Only links to the web or mail may leave the app.
    var mayOpen: Bool { ["https", "http", "mailto"].contains(scheme?.lowercased() ?? "") }
}

private struct QuoteTextKey: EnvironmentKey { static let defaultValue: (@MainActor (String) -> Void)? = nil }

extension EnvironmentValues {
    /// Set where a selected part of a text can be quoted.
    var quoteText: (@MainActor (String) -> Void)? {
        get { self[QuoteTextKey.self] }
        set { self[QuoteTextKey.self] = newValue }
    }
}

/// SwiftUI's own text can only be copied as a whole, and its menu cannot be added to.
struct SelectableText: UIViewRepresentable {
    let text: NSAttributedString
    let accent: UIColor
    let quote: @MainActor (String) -> Void

    @MainActor final class Coordinator: NSObject, UITextViewDelegate {
        var quote: (@MainActor (String) -> Void)?
        var open: OpenURLAction?

        func textView(_ view: UITextView, primaryActionFor item: UITextItem, defaultAction: UIAction) -> UIAction? {
            guard case .link(let link) = item.content else { return defaultAction }
            return UIAction { [weak self] _ in self?.open?(link) }
        }

        /// iOS knows nothing to offer for a file on the Mac.
        func textView(_ view: UITextView, menuConfigurationFor item: UITextItem, defaultMenu: UIMenu) -> UITextItem.MenuConfiguration? {
            if case .link(let link) = item.content, !link.mayOpen { return nil }
            return .init(menu: defaultMenu)
        }

        func textView(_ view: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]) -> UIMenu? {
            guard range.length > 0 else { return nil }
            let part = (view.text as NSString).substring(with: range)
            let action = UIAction(title: String(localized: "Quote"), image: UIImage(named: "message-square-quote")) { [weak self, weak view] _ in
                view?.selectedTextRange = nil
                self?.quote?(part)
            }
            return UIMenu(children: [action] + suggestedActions)
        }
    }

    /// VoiceOver reads it like any other text, not as a field.
    final class MessageView: UITextView {
        var open: OpenURLAction?

        override var accessibilityLabel: String? { get { text } set {} }
        override var accessibilityValue: String? { get { nil } set {} }
        override var accessibilityTraits: UIAccessibilityTraits { get { .staticText } set {} }
        override var accessibilityCustomActions: [UIAccessibilityCustomAction]? {
            get {
                var actions: [UIAccessibilityCustomAction] = []
                attributedText.enumerateAttribute(.link, in: NSRange(location: 0, length: attributedText.length)) { link, range, _ in
                    guard let link = link as? URL else { return }
                    actions.append(UIAccessibilityCustomAction(name: attributedText.attributedSubstring(from: range).string) { [weak self] _ in
                        self?.open?(link)
                        return true
                    })
                }
                return actions
            }
            set {}
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> MessageView {
        let view = MessageView()
        (view.isEditable, view.isScrollEnabled, view.backgroundColor) = (false, false, .clear)
        (view.textContainerInset, view.textContainer.lineFragmentPadding) = (.zero, 0)
        // The text brings its own colours, links too.
        view.linkTextAttributes = [:]
        view.delegate = context.coordinator
        return view
    }

    func updateUIView(_ view: MessageView, context: Context) {
        context.coordinator.quote = quote
        (context.coordinator.open, view.open) = (context.environment.openURL, context.environment.openURL)
        view.tintColor = accent
        if !view.attributedText.isEqual(to: text) { view.attributedText = text }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: MessageView, context: Context) -> CGSize? {
        let width = min(proposal.width ?? 10_000, 10_000)
        let size = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: min(size.width.rounded(.up), width), height: size.height.rounded(.up))
    }
}
