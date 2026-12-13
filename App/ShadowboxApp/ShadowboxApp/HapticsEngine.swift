import CoreHaptics
import ShadowboxCore

/// Custom Core Haptics patterns. Missing hardware (the simulator, some iPads) is a no-op.
final class HapticsEngine {
    private var engine: CHHapticEngine?
    private var supports = false
    private var running = false

    func start() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics else {
            supports = false
            return
        }
        do {
            let engine = try CHHapticEngine()
            engine.playsHapticsOnly = true
            engine.isAutoShutdownEnabled = false
            engine.resetHandler = { [weak self] in
                guard let self, self.running else { return }
                try? self.engine?.start()
            }
            engine.stoppedHandler = { [weak self] _ in
                guard let self, self.running else { return }
                try? self.engine?.start()
            }
            try engine.start()
            self.engine = engine
            supports = true
            running = true
        } catch {
            supports = false
            running = false
        }
    }

    func stop() {
        running = false
        engine?.stop(completionHandler: nil)
        engine = nil
    }

    func play(_ events: [EngineEvent]) {
        guard supports, let engine else { return }
        for event in events {
            guard case .haptic(let cue) = event else { continue }
            play(cue, on: engine)
        }
    }

    private func play(_ cue: HapticCue, on engine: CHHapticEngine) {
        do {
            let pattern = try pattern(for: cue)
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: 0)
        } catch {
            return
        }
    }

    private func pattern(for cue: HapticCue) throws -> CHHapticPattern {
        let intensity = Float(min(1, max(0.15, cue.intensity)))
        switch cue.pattern {
        case .cleanSlipTick:
            return try CHHapticPattern(events: [
                transient(time: 0, intensity: 0.28 + intensity * 0.35, sharpness: 0.9)
            ], parameters: [CHHapticDynamicParameter]())

        case .blockedThud:
            return try CHHapticPattern(events: [
                continuous(time: 0, duration: 0.13, intensity: 0.35 + intensity * 0.35, sharpness: 0.12)
            ], parameters: [CHHapticDynamicParameter]())

        case .cleanCounterCrack:
            let tail = CHHapticParameterCurve(
                parameterID: .hapticIntensityControl,
                controlPoints: [
                    .init(relativeTime: 0, value: 1),
                    .init(relativeTime: 0.16, value: 0.15)
                ],
                relativeTime: 0.012
            )
            return try CHHapticPattern(events: [
                transient(time: 0, intensity: 0.7 + intensity * 0.3, sharpness: 1),
                continuous(time: 0.012, duration: 0.16, intensity: 0.55 * intensity, sharpness: 0.42)
            ], parameterCurves: [tail])

        case .playerHitStagger:
            return try CHHapticPattern(events: [
                continuous(time: 0, duration: 0.18, intensity: 0.75 + intensity * 0.25, sharpness: 0.06),
                continuous(time: 0.2, duration: 0.16, intensity: 0.55 * intensity, sharpness: 0.04)
            ], parameters: [CHHapticDynamicParameter]())

        case .lowStaminaHeartbeat:
            let bump = 0.3 + intensity * 0.45
            return try CHHapticPattern(events: [
                continuous(time: 0, duration: 0.07, intensity: bump, sharpness: 0.18),
                continuous(time: 0.16, duration: 0.05, intensity: bump * 0.65, sharpness: 0.14)
            ], parameters: [CHHapticDynamicParameter]())

        case .guardBreak:
            return try CHHapticPattern(events: [
                transient(time: 0, intensity: 1, sharpness: 0.55),
                continuous(time: 0.02, duration: 0.34, intensity: 0.85, sharpness: 0.08)
            ], parameters: [CHHapticDynamicParameter]())

        case .duck:
            return try CHHapticPattern(events: [
                transient(time: 0, intensity: 0.22, sharpness: 0.35)
            ], parameters: [CHHapticDynamicParameter]())

        case .probeTap:
            return try CHHapticPattern(events: [
                transient(time: 0, intensity: 0.25 + intensity * 0.2, sharpness: 0.7)
            ], parameters: [CHHapticDynamicParameter]())

        case .bell:
            return try CHHapticPattern(events: [
                transient(time: 0, intensity: 0.4, sharpness: 0.25)
            ], parameters: [CHHapticDynamicParameter]())

        case .clapper:
            return try CHHapticPattern(events: [
                transient(time: 0, intensity: 0.45, sharpness: 0.55),
                transient(time: 0.09, intensity: 0.38, sharpness: 0.5)
            ], parameters: [CHHapticDynamicParameter]())
        }
    }

    private func transient(time: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticTransient,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
            ],
            relativeTime: time
        )
    }

    private func continuous(time: TimeInterval, duration: TimeInterval, intensity: Float, sharpness: Float) -> CHHapticEvent {
        CHHapticEvent(
            eventType: .hapticContinuous,
            parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness)
            ],
            relativeTime: time,
            duration: duration
        )
    }
}
