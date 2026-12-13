import SwiftUI
import UIKit
import ShadowboxCore

/// Full-screen black pad. One finger:
/// swipe left or right to slip, swipe down to duck, hold to guard,
/// tap the centre to jab, tap either half to punch.
/// Two quick fingers leave the bout.
struct RingTouchView: UIViewRepresentable {
    var finished: Bool
    var accessValue: String
    var onAction: (PlayerAction) -> Void
    var onAbort: () -> Void
    var onDone: () -> Void

    func makeUIView(context: Context) -> PadView {
        let view = PadView()
        view.backgroundColor = .black
        view.isMultipleTouchEnabled = true
        view.isExclusiveTouch = true
        view.isAccessibilityElement = true
        view.accessibilityTraits = .allowsDirectInteraction
        view.accessibilityLabel = "Eyes closed pad. Swipe to slip, swipe down to duck, hold to guard, tap a side to punch, tap the centre to jab. Two fingers to quit."
        return view
    }

    func updateUIView(_ view: PadView, context: Context) {
        view.finished = finished
        view.onAction = onAction
        view.onAbort = onAbort
        view.onDone = onDone
        view.accessibilityValue = accessValue
    }
}

final class PadView: UIView {
    var finished = false
    var onAction: ((PlayerAction) -> Void)?
    var onAbort: (() -> Void)?
    var onDone: (() -> Void)?

    private final class Finger {
        var start: CGPoint
        var resolved = false
        var holding = false
        var moved = false
        init(_ start: CGPoint) { self.start = start }
    }

    private var fingers: [ObjectIdentifier: Finger] = [:]
    private var chord = false
    private var chordGesture = false
    private var pendingTaps: [CGPoint] = []

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        if fingers.count + touches.count >= 2 {
            chord = true
        }
        for touch in touches {
            let finger = Finger(touch.location(in: self))
            let id = ObjectIdentifier(touch)
            fingers[id] = finger
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.17) { [weak self] in
                self?.resolveHold(id)
            }
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            guard let finger = fingers[id], !finger.resolved else { continue }
            let point = touch.location(in: self)
            let dx = point.x - finger.start.x
            let dy = point.y - finger.start.y
            if hypot(dx, dy) > 18 {
                finger.moved = true
            }
            guard !finished else { continue }
            if abs(dx) > 46 && abs(dx) > abs(dy) * 1.1 {
                finger.resolved = true
                chordGesture = true
                onAction?(dx > 0 ? .slipRight : .slipLeft)
            } else if dy > 46 && dy > abs(dx) {
                finger.resolved = true
                chordGesture = true
                onAction?(.duck)
            }
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            guard let finger = fingers.removeValue(forKey: id) else { continue }
            if finger.holding {
                chordGesture = true
                onAction?(.guardEnd)
                continue
            }
            if finger.resolved || finger.moved { continue }
            pendingTaps.append(finger.start)
        }
        guard fingers.isEmpty else { return }
        flush()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        for touch in touches {
            let id = ObjectIdentifier(touch)
            if let finger = fingers.removeValue(forKey: id), finger.holding {
                onAction?(.guardEnd)
            }
        }
        if fingers.isEmpty {
            pendingTaps.removeAll()
            chord = false
            chordGesture = false
        }
    }

    private func flush() {
        let taps = pendingTaps
        let wasChord = chord
        let gestured = chordGesture
        pendingTaps.removeAll()
        chord = false
        chordGesture = false

        if finished {
            if !taps.isEmpty || gestured {
                onDone?()
            }
            return
        }
        if wasChord && !gestured && !taps.isEmpty {
            onAbort?()
            return
        }
        if wasChord { return }
        for point in taps {
            fireTap(point)
        }
    }

    private func fireTap(_ point: CGPoint) {
        let width = max(bounds.width, 1)
        let centre = width * 0.14
        if abs(point.x - width / 2) <= centre {
            onAction?(.probeJab)
        } else if point.x < width / 2 {
            onAction?(.counterLeft)
        } else {
            onAction?(.counterRight)
        }
    }

    private func resolveHold(_ id: ObjectIdentifier) {
        guard let finger = fingers[id], !finger.resolved, !finger.moved, !finished else { return }
        finger.resolved = true
        finger.holding = true
        chordGesture = true
        onAction?(.guardStart)
    }
}
