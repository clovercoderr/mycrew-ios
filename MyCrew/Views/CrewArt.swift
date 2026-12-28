import CrewKit
import SwiftUI

// Everything that shows Kiro Crew's ghosts or a bot's face is in this file and in the asset folder "CrewArt", so it can be
// exchanged in one place. The art is Kiro Crew's, see NOTICE.

enum CrewArt {
    /// The ghost pair for bots.
    static let bots = "crew-members"
    static let ghost = "ghost-mark"
}

/// A bot's face as Kiro Crew shows it: its ghost, a pose, or the picture somebody uploaded.
/// shortcut: a bot with an appearance pack has its ghost, draw packs here when somebody uses one
struct BotFace: View {
    let bot: Bot
    var size: CGFloat = 36
    var isWorking = false
    @EnvironmentObject private var app: AppModel
    @Environment(\.theme) private var theme
    @Environment(\.zoom) private var zoom
    @ViewState private var picture: UIImage?
    private static let pictures = NSCache<NSString, UIImage>()

    private var key: String? {
        guard case .picture(let version) = bot.face else { return nil }
        return "\(app.base?.host() ?? "") \(bot.id) \(version)"
    }

    var body: some View {
        drawing
            .zoomFrame(width: size, height: size)
            .background(theme.bgElevated)
            .clipShape(.circle)
            .overlay { Circle().strokeBorder(theme.border) }
            .accessibilityHidden(true)
            .task(id: "\(key ?? "") \(app.isConnected)") {
                guard let key else { picture = nil; return }
                picture = Self.pictures.object(forKey: key as NSString)
                guard picture == nil, app.isConnected, let data = try? await app.gateway.picture(of: bot), let loaded = UIImage(data: data) else { return }
                Self.pictures.setObject(loaded, forKey: key as NSString)
                picture = loaded
            }
    }

    @ViewBuilder private var drawing: some View {
        if let picture, key != nil { Image(uiImage: picture).resizable().scaledToFill() } else if UIImage(named: "face-body") == nil {
            Text(verbatim: String(bot.name.prefix(1)).uppercased()).font(TextStyle.rowTitle.font(size * 0.42 * zoom)).foregroundStyle(theme.text)
        } else {
            switch bot.face {
            case .pose(let name, let color): Moving(isOn: isWorking, size: size) { Image(CrewArt.pose(name)).resizable() }.background(CrewArt.color(color))
            case .ghost(let ghost): GhostFace(ghost: ghost, size: size, isWorking: isWorking)
            default: GhostFace(ghost: .drawn(for: bot.agent ?? bot.id), size: size, isWorking: isWorking)
            }
        }
    }
}

/// A worker's face: its bot's, or a ghost of its own.
struct WorkerFace: View {
    let id: String
    let bot: Bot?
    var size: CGFloat = 36
    var isWorking = false
    @Environment(\.theme) private var theme

    var body: some View {
        if let bot { BotFace(bot: bot, size: size, isWorking: isWorking) } else {
            GhostFace(ghost: .drawn(for: id), size: size, isWorking: isWorking)
                .zoomFrame(width: size, height: size)
                .clipShape(.circle)
                .overlay { Circle().strokeBorder(theme.border) }
                .accessibilityHidden(true)
        }
    }
}

private extension CrewArt {
    static func pose(_ name: String) -> String { UIImage(named: "face-\(name)") == nil ? "face-pose-1" : "face-\(name)" }
    static func color(_ css: String) -> Color { (RGBA(css) ?? RGBA(red: 0x90, green: 0x46, blue: 0xFF)).color }
}

private struct GhostFace: View {
    let ghost: Bot.Ghost
    let size: CGFloat
    let isWorking: Bool

    var body: some View {
        Moving(isOn: isWorking, size: size) {
            ZStack {
                part("body")
                if ghost.blush { part("blush") }
                part("eyes-\(ghost.eyes)")
                part("brows-\(ghost.brows)")
                part("mouth-\(ghost.mouth)")
                part("accessory-\(ghost.accessory)")
                part("prop-\(ghost.prop)")
            }
        }
        .scaleEffect(x: ghost.flip ? -1 : 1)
        .background(CrewArt.color(ghost.tile))
    }

    /// A part this version does not know is left out, as on the web page.
    @ViewBuilder private func part(_ name: String) -> some View {
        if let image = UIImage(named: "face-\(name)") { Image(uiImage: image).resizable() }
    }
}

/// Kiro Crew's small up, down and sideways of a bot at work. Its numbers are for a drawing 1200 wide.
private struct Moving<Drawing: View>: View {
    let isOn: Bool
    let size: CGFloat
    @ViewBuilder let drawing: Drawing
    @Environment(\.accessibilityReduceMotion) private var isStill
    @Environment(\.scenePhase) private var phase

    var body: some View {
        if isOn, !isStill {
            TimelineView(.animation(minimumInterval: 1 / 30, paused: phase != .active)) { context in
                let time = context.date.timeIntervalSinceReferenceDate
                let up = (1 - cos(time * 2 * .pi / 2.4)) / 2, side = -cos(time * 2 * .pi / (2.4 * 1.85))
                drawing
                    .scaleEffect(x: 1.02 - 0.03 * up, y: 0.98 + 0.04 * up, anchor: UnitPoint(x: 0.5, y: 985 / 1200))
                    .zoomOffset(y: (5 - 19 * up) / 1200 * size)
                    .rotationEffect(.degrees(1.6 * side), anchor: UnitPoint(x: 0.5, y: 620 / 1200))
                    .scaleEffect(0.97)
                    .zoomOffset(y: 12 / 1200 * size)
            }
        } else { drawing }
    }
}

extension Bot.Ghost {
    /// The face that belongs to a name, the same one as on the Mac: DiceBear's random numbers in Kiro Crew's order.
    static func drawn(for name: String) -> Bot.Ghost {
        var random = NameRandom(name)
        let eyes = random.pick(eyes), mouth = random.pick(mouths)
        let accessory = random.isWithin(55) ? random.pick(accessories) : "none"
        let blush = random.isWithin(35), flip = random.isWithin(40), tile = random.pick(tiles), brows = random.pick(brows)
        return Bot.Ghost(eyes: eyes, brows: brows, mouth: mouth, accessory: accessory, prop: random.isWithin(30) ? random.pick(props) : "none",
                         blush: blush, flip: flip, tile: tile)
    }

    // Names that stand more than once are drawn more often.
    private static let eyes = words("canon canon canon canon closed closed sleepy wink wide sparkle visor glasses cross squint swirl heart cyclops")
    private static let brows = words("none none none none raised angry flat")
    private static let mouths = words("none none none smile smile open cat oh grin tongue wobble smirk")
    private static let accessories = words("antenna halo cap phones bow crown beanie party flower bandana hardhat")
    private static let props = words("mug glass wrench bolt star term heart")
    private static let tiles = words("#de2121 #21de21 #21a5de #3d259d #eeae4f #ee4fee #259d85 #9d2561 #9d6725 #25679d #979d25 #ee4f7e #21d4de #ee7e4f")
    private static func words(_ text: String) -> [String] { text.split(separator: " ").map(String.init) }

    private struct NameRandom {
        private var value: Int32 = 0

        init(_ name: String) {
            for unit in name.utf16.prefix(1024) {
                value = (value << 5) &- value &+ Int32(unit)
                step()
            }
            if value == 0 { value = 1 }
        }

        private mutating func step() {
            value ^= value << 13
            value ^= value >> 17
            value ^= value << 5
        }

        private mutating func number(_ low: Int, _ high: Int) -> Int {
            step()
            return Int(((Double(value) + 2_147_483_648) / 4_294_967_295 * Double(high + 1 - low) + Double(low)).rounded(.down))
        }

        mutating func isWithin(_ percent: Int) -> Bool { number(1, 100) <= percent }
        mutating func pick(_ all: [String]) -> String { all[min(number(0, all.count - 1), all.count - 1)] }
    }
}

/// Kiro Crew's row of four ghosts taking turns with four others.
struct ThinkingGhosts: View {
    @Environment(\.accessibilityReduceMotion) private var isStill
    @Environment(\.scenePhase) private var phase
    @ViewState private var start = Date()
    @ViewState private var isVisible = true

    private static let cycle = 2.8

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: isStill || phase != .active || !isVisible)) { context in
            HStack(spacing: 5) {
                ForEach(0..<4, id: \.self) { place in
                    let time = isStill ? 0 : max(0, context.date.timeIntervalSince(start) - Double(place) * 0.25)
                    let point = time.truncatingRemainder(dividingBy: Self.cycle) / Self.cycle, round = Int(time / Self.cycle)
                    ZStack {
                        // The first pictures change at 2.0 s, the others at 0.8 s, each while it cannot be seen.
                        ghost(Self.pose(place, layer: 0, set: round + (point * Self.cycle >= 2 ? 1 : 0)), Self.first.value(at: point))
                        if !isStill { ghost(Self.pose(place, layer: 1, set: round + (point * Self.cycle >= 0.8 ? 1 : 0)), Self.second.value(at: point)) }
                    }
                    .zoomFrame(width: 14, height: 14)
                }
            }
        }
        .onScrollVisibilityChange(threshold: 0.01) { isVisible = $0 }
        .accessibilityHidden(true)
    }

    private func ghost(_ pose: Int, _ look: Look) -> some View {
        Image("pose-\(pose)").resizable().scaledToFit().scaleEffect(look.size).zoomOffset(y: look.y).opacity(look.opacity)
    }

    /// Two rows of four, always different from each other and from the ones before.
    private static let sets: [[Int]] = {
        var sets: [[Int]] = []
        for _ in 0..<16 {
            let last = sets.last ?? []
            var next = Array((1...8).shuffled().prefix(4))
            while Set(next) == Set(last) { next = Array((1...8).shuffled().prefix(4)) }
            sets.append(next)
        }
        return sets
    }()

    private static func pose(_ place: Int, layer: Int, set: Int) -> Int {
        let four = sets[set % sets.count]
        return layer == 0 ? four[place] : (1...8).filter { !four.contains($0) }[place]
    }

    private struct Look { let opacity: Double, y: Double, size: Double }

    private struct Track {
        let points: [(at: Double, look: Look)]
        func value(at now: Double) -> Look {
            guard let next = points.firstIndex(where: { $0.at > now }), next > 0 else { return points[points.count - 1].look }
            let (a, b) = (points[next - 1], points[next])
            let part = UnitCurve.easeInOut.value(at: (now - a.at) / (b.at - a.at))
            func mix(_ from: Double, _ to: Double) -> Double { from + (to - from) * part }
            return Look(opacity: mix(a.look.opacity, b.look.opacity), y: mix(a.look.y, b.look.y), size: mix(a.look.size, b.look.size))
        }
    }

    private static let shown = Look(opacity: 1, y: 0, size: 1), above = Look(opacity: 0, y: -3, size: 0.6), below = Look(opacity: 0, y: 3, size: 0.6)
    private static let first = Track(points: [(0, shown), (0.3, shown), (0.38, above), (0.45, below), (0.82, below), (0.9, shown), (1, shown)])
    private static let second = Track(points: [(0, below), (0.38, below), (0.45, Look(opacity: 1, y: -2, size: 1)), (0.55, shown), (0.82, shown), (0.9, above), (1, below)])
}

struct ThinkingRow: View {
    @Environment(\.theme) private var theme
    var body: some View {
        HStack(spacing: 8) {
            ThinkingGhosts()
            Text("Thinking…").style(.thinking).foregroundStyle(theme.muted)
        }
        .zoomPadding(.vertical, 2)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Thinking")
    }
}
