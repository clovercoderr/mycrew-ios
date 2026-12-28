import SwiftUI

/// As wide as the text when its columns fit, otherwise it scrolls sideways.
struct TableView: View {
    let table: Markdown.Table
    let look: TextLook
    @Environment(\.zoom) private var zoom

    var body: some View {
        ViewThatFits(in: .horizontal) {
            grid(isWide: false)
            ScrollView(.horizontal) { grid(isWide: true) }.scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("table")
    }

    private func grid(isWide: Bool) -> some View {
        let columns = table.sides.count
        return TableLayout(columns: columns, isWide: isWide, zoom: zoom) {
            ForEach(0..<table.rows.count * columns, id: \.self) { index in
                let row = index / columns, column = index % columns
                TableCell(text: table.rows[row][column], side: table.sides[column], isHead: row == 0, isLast: row == table.rows.count - 1, look: look)
            }
        }
    }
}

private struct TableCell: View {
    let text: AttributedString
    let side: Markdown.Table.Side
    let isHead: Bool, isLast: Bool
    let look: TextLook
    @Environment(\.theme) private var theme

    var body: some View {
        InlineText(text, style: isHead ? .tableHead : .body, look: isHead ? look.asStrong : look, side: side)
            .zoomPadding(.trailing, 14)
            .zoomPadding(.vertical, isHead ? 6 : 8)
            .zoomFrame(maxWidth: .infinity, maxHeight: .infinity, alignment: side == .center ? .top : side == .right ? .topTrailing : .topLeading)
            .overlay(alignment: .bottom) { if isHead || !isLast { (isHead ? theme.borderStrong : theme.border).zoomFrame(height: 1) } }
    }
}

private struct TableLayout: Layout {
    let columns: Int
    /// Columns get the room their text wants. Otherwise they share the width that is there.
    let isWide: Bool
    /// Narrower than the first, a column is a stack of single words.
    private let narrow: CGFloat, comfortable: CGFloat

    /// The width each column needs at least, and the one it would like.
    typealias Cache = [(least: CGFloat, best: CGFloat)]

    init(columns: Int, isWide: Bool, zoom: CGFloat) { (self.columns, self.isWide, narrow, comfortable) = (columns, isWide, 92 * zoom, 260 * zoom) }

    func makeCache(subviews: Subviews) -> Cache {
        (0..<columns).map { column in
            var width: (least: CGFloat, best: CGFloat) = (0, 0)
            for index in stride(from: column, to: subviews.count, by: columns) {
                let wish = subviews[index].sizeThatFits(.unspecified).width.rounded(.up)
                // A header stays in one line, as long as it is not a sentence.
                width.least = max(width.least, min(wish, index < columns ? comfortable / 2 : narrow))
                width.best = max(width.best, wish)
            }
            return width
        }
    }

    private func widths(_ room: CGFloat?, _ cache: Cache) -> [CGFloat] {
        if isWide { return cache.map { min($0.best, comfortable) } }
        let least = cache.map(\.least), sum = least.reduce(0, +)
        guard let room, room.isFinite, room > sum else { return least }
        let wishes = cache.map { $0.best - $0.least }, wanted = wishes.reduce(0, +), free = room - sum
        if wanted > free { return zip(least, wishes).map { $0 + free * $1 / wanted } }
        return cache.map { $0.best + (free - wanted) / CGFloat(columns) }
    }

    private func heights(_ widths: [CGFloat], _ subviews: Subviews) -> [CGFloat] {
        stride(from: 0, to: subviews.count, by: columns).map { start in
            (0..<columns).map { subviews[start + $0].sizeThatFits(ProposedViewSize(width: widths[$0], height: nil)).height }.max() ?? 0
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) -> CGSize {
        let widths = widths(proposal.width, cache)
        return CGSize(width: widths.reduce(0, +), height: heights(widths, subviews).reduce(0, +))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout Cache) {
        let widths = widths(bounds.width, cache)
        var y = bounds.minY
        for (row, height) in heights(widths, subviews).enumerated() {
            var x = bounds.minX
            for column in 0..<columns {
                subviews[row * columns + column].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(width: widths[column], height: height))
                x += widths[column]
            }
            y += height
        }
    }
}
