import SwiftUI
import UIKit

/// Two fingers change the size of the conversation. What is between them stays between them while the text wraps anew.
@MainActor
final class ChatPinch: ObservableObject {
    /// The size while the fingers are down and a moment longer; nil otherwise.
    @Published private(set) var percent: Int?
    @Published private(set) var isPinching = false

    /// Brings an item back on screen that a large step has pushed so far away that the lazy list let go of it.
    var find: ((String) -> Void)?

    private var isFound = true
    private var frames: [String: CGRect] = [:]
    private var place: (item: String, part: CGFloat)?
    private var finger: CGFloat = 0
    private var start: Double = 0
    private weak var scroller: UIScrollView?
    private var ending: Task<Void, Never>?

    func begin(at y: CGFloat, in scroller: UIScrollView?, from percent: Int) {
        ending?.cancel()
        (frames, place, finger, start, self.scroller) = ([:], nil, y, Double(percent), scroller)
        (self.percent, isPinching) = (percent, true)
    }

    func move(to y: CGFloat, scale: CGFloat) {
        guard isPinching else { return }
        finger = y
        // The items say where they are once the pinch has begun.
        if place == nil { take() }
        let new = ChatScale.limited(start * scale)
        if new != percent { change(to: new) } else { hold() }
    }

    /// The new size, to be kept.
    func end() -> Int? {
        guard isPinching, let last = percent else { return nil }
        finish()
        return last
    }

    /// Two fingers tapped twice: back to normal.
    func reset(at y: CGFloat, in scroller: UIScrollView?, from old: Int, keep: @escaping (Int) -> Void) {
        begin(at: y, in: scroller, from: old)
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            take()
            change(to: ChatScale.normal)
            keep(ChatScale.normal)
            finish()
        }
    }

    private func change(to new: Int) {
        (percent, isFound) = (new, false)
        Task {
            try? await Task.sleep(for: .milliseconds(60))
            if !isFound, let place { find?(place.item) }
        }
    }

    private func finish() {
        isPinching = false
        ending = Task {
            // The last layout still has to be put right; after that the person may scroll.
            try? await Task.sleep(for: .milliseconds(500))
            if !Task.isCancelled { place = nil }
            try? await Task.sleep(for: .milliseconds(400))
            if !Task.isCancelled { percent = nil }
        }
    }

    func report(_ frame: CGRect, of item: String) {
        frames[item] = frame
        if item == place?.item {
            isFound = true
            hold()
        }
    }

    private func take() {
        func distance(_ frame: CGRect) -> CGFloat { max(frame.minY - finger, finger - frame.maxY, 0) }
        guard let near = frames.min(by: { distance($0.value) < distance($1.value) }), near.value.height > 0 else { return }
        place = (near.key, (finger - near.value.minY) / near.value.height)
    }

    /// Moves the text by as much as the new size has pushed the place away.
    private func hold() {
        guard let place, let frame = frames[place.item], let scroller else { return }
        // The person is scrolling again.
        if !isPinching, scroller.isTracking { return self.place = nil }
        let away = frame.minY + place.part * frame.height - finger
        let least = -scroller.adjustedContentInset.top
        let most = max(least, scroller.contentSize.height + scroller.adjustedContentInset.bottom - scroller.bounds.height)
        let target = min(max(scroller.contentOffset.y + away, least), most)
        let step = target - scroller.contentOffset.y
        guard abs(step) > 0.5 else { return }
        scroller.contentOffset.y = target
        // The items report their new place later. Until then this keeps the same step from being made twice.
        frames = frames.mapValues { $0.offsetBy(dx: 0, dy: -step) }
    }
}

/// UIKit's own recognizers, because they can take over from the scrolling that two fingers often start with.
struct PinchGesture: UIGestureRecognizerRepresentable {
    let pinch: ChatPinch
    let percent: Int
    let keep: (Int) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Alongside { Alongside() }

    func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let recognizer = UIPinchGestureRecognizer()
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPinchGestureRecognizer, context: Context) {
        let y = recognizer.location(in: nil).y
        switch recognizer.state {
        case .began: pinch.begin(at: y, in: recognizer.scroller, from: percent)
        // With one finger left its middle would jump.
        case .changed: if recognizer.numberOfTouches > 1 { pinch.move(to: y, scale: recognizer.scale) }
        case .ended, .cancelled, .failed: if let last = pinch.end() { keep(last) }
        default: break
        }
    }

    final class Alongside: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && other.view is UIScrollView
        }
    }
}

struct TwoFingerDoubleTap: UIGestureRecognizerRepresentable {
    let act: (CGFloat, UIScrollView?) -> Void

    func makeUIGestureRecognizer(context: Context) -> UITapGestureRecognizer {
        let recognizer = UITapGestureRecognizer()
        (recognizer.numberOfTapsRequired, recognizer.numberOfTouchesRequired) = (2, 2)
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UITapGestureRecognizer, context: Context) {
        if recognizer.state == .ended { act(recognizer.location(in: nil).y, recognizer.scroller) }
    }
}

private extension UIGestureRecognizer {
    /// The conversation's scroll view: the outermost one under the fingers, as tables and code have their own.
    var scroller: UIScrollView? {
        var found: UIScrollView?
        var next = view?.hitTest(location(in: view), with: nil)
        while let view = next {
            if let scroller = view as? UIScrollView, !(scroller is UITextView) { found = scroller }
            next = view.superview
        }
        return found
    }
}
