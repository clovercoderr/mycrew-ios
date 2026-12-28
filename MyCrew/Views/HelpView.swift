import SwiftUI

/// How to reach the Mac from anywhere. Only instructions: nothing here is saved or changes the app.
struct HelpView: View {
    let scan: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.theme) private var theme
    @ViewState private var way: Way?

    private enum Way { case tailscale, domain }
    private let isPad = UIDevice.current.userInterfaceIdiom == .pad

    var body: some View {
        ScrollView {
            Group { if let way { steps(way) } else { choices } }
                .zoomFrame(maxWidth: .infinity, alignment: .leading)
                .zoomPadding(.horizontal, 24)
                .zoomPadding(.vertical, 8)
                .belowFloatingTop()
        }
        .floatingTop {
            HStack {
                if way == nil { FloatingButton("Close", "x") { dismiss() } } else { FloatingButton("Back", "chevron-left") { withAnimation(Motion.leave) { way = nil } } }
                Spacer(minLength: 0)
            }
            .zoomPadding(12)
        }
        .safeAreaInset(edge: .bottom) {
            if let way {
                VStack(spacing: 4) {
                    Button("Scan QR code", action: scan).buttonStyle(CrewButton(.main, isBig: true))
                    if way == .tailscale, let store = URL(string: "https://apps.apple.com/app/tailscale/id1470499037") {
                        Button("Get Tailscale") { openURL(store) }.buttonStyle(CrewButton(.text, isBig: true))
                    }
                }
                .zoomPadding(.horizontal, 24)
                .zoomPadding(.bottom, 8)
            }
        }
        .background(theme.bg.ignoresSafeArea())
        .accessibilityAction(.escape) { if way == nil { dismiss() } else { way = nil } }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 12) {
            title("Reach your Mac from anywhere", "Choose one way and set it up once.")
            card(.tailscale, "smartphone", Palette.Tile.blue, "Tailscale", "Best for most people",
                 isPad ? "An app connects your iPad securely to your Mac." : "An app connects your iPhone securely to your Mac.")
            card(.domain, "globe", Palette.Tile.green, "Your own domain", "With Cloudflare", "For people who already have a domain.")
        }
    }

    private func title(_ title: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).style(.pageTitle).foregroundStyle(theme.textStrong).accessibilityAddTraits(.isHeader)
            Text(text).style(.body).foregroundStyle(theme.muted)
        }
    }

    private func card(_ way: Way, _ icon: String, _ color: Color, _ title: LocalizedStringKey, _ tag: LocalizedStringKey, _ text: LocalizedStringKey) -> some View {
        Button { withAnimation(Motion.leave) { self.way = way } } label: {
            HStack(spacing: 12) {
                ColorTile(icon: icon, color: color)
                VStack(alignment: .leading, spacing: 4) {
                    ViewThatFits {
                        HStack(spacing: 8) { heading(title); badge(tag) }
                        VStack(alignment: .leading, spacing: 4) { heading(title); badge(tag) }
                    }
                    Text(text).style(.note).foregroundStyle(theme.muted)
                }
                Spacer(minLength: 0)
                Icon("chevron-right", 15).foregroundStyle(theme.mutedStrong)
            }
            .multilineTextAlignment(.leading)
            .zoomPadding(16)
            .background(theme.card, in: .rect(cornerRadius: Radius.message))
            .overlay { RoundedRectangle(cornerRadius: Radius.message).strokeBorder(theme.border) }
        }
        .buttonStyle(RowButton(radius: Radius.message))
    }

    private func heading(_ title: LocalizedStringKey) -> some View { Text(title).style(.card).foregroundStyle(theme.textStrong) }
    private func badge(_ tag: LocalizedStringKey) -> some View {
        Text(tag).style(.tag).foregroundStyle(theme.badgeText).zoomPadding(.horizontal, 8).background(theme.accentSubtle, in: .rect(cornerRadius: Radius.badge)).fixedSize()
    }

    @ViewBuilder private func steps(_ way: Way) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            switch way {
            case .tailscale:
                title("Tailscale", isPad ? "Connects your iPad securely to your Mac." : "Connects your iPhone securely to your Mac.")
                NumberedStep(1, isPad ? "Install Tailscale on the Mac and on this iPad." : "Install Tailscale on the Mac and on this iPhone.")
                NumberedStep(2, "Sign in to the same account on both.")
                NumberedStep(3, "In Kiro Crew on your Mac, click “Connect your phone” and scan the QR code.")
            case .domain:
                title("Your own domain", "Your Mac gets its own address on the internet, for example crew.example.com.")
                NumberedStep(1, "Connect your domain to the Mac in Cloudflare.", note: "Cloudflare calls this “Tunnel”.")
                NumberedStep(2, "Protect the address with its own sign-in.", note: "Cloudflare calls this “Access”.")
                NumberedStep(3, "Enter the address in Kiro Crew. Then click “Connect your phone” and scan the QR code.")
            }
        }
    }
}
