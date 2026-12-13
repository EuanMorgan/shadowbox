import AVFoundation
import Combine
import QuartzCore
import ShadowboxCore
import UIKit

/// Drives the combat clock, the HRTF mixer, haptics, and the between-round voice.
/// Speech is only the introductions, the corner, and the result. The round itself stays quiet.
final class BoutSession: NSObject, ObservableObject {
    @Published private(set) var finished = false
    @Published private(set) var accessValue = "Waiting for the bell"

    private var combat: CombatEngine?
    private let audio = SpatialAudioEngine()
    private let haptics = HapticsEngine()
    private let head = HeadMotionController()
    private let speech = AVSpeechSynthesizer()
    private var link: CADisplayLink?
    private var wasLive = false
    private var lastAnnouncedSecond = -1

    func start(mode: BoutMode, headTracking: Bool) {
        stop()
        let engine = CombatEngine(mode: mode, seed: UInt64.random(in: 1...UInt64.max))
        combat = engine
        finished = false
        wasLive = false
        lastAnnouncedSecond = -1
        audio.start()
        haptics.start()
        UIApplication.shared.isIdleTimerDisabled = true
        head.onAction = { [weak self] action in
            self?.perform(action)
        }
        if headTracking {
            head.setEnabled(true)
        }
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func perform(_ action: PlayerAction) {
        guard let combat, !finished else { return }
        let events = combat.perform(action)
        deliver(events)
    }

    func stop() {
        link?.invalidate()
        link = nil
        head.setEnabled(false)
        head.onAction = nil
        audio.stop()
        haptics.stop()
        speech.stopSpeaking(at: .immediate)
        UIApplication.shared.isIdleTimerDisabled = false
        combat = nil
    }

    @objc private func step(_ link: CADisplayLink) {
        guard let combat else { return }
        let dt = link.targetTimestamp - link.timestamp
        let step = (dt > 0 && dt < 0.1) ? dt : link.duration
        deliver(combat.tick(dt: step))
        let snapshot = combat.snapshot
        audio.syncBreath(snapshot)
        audio.setListenerYaw(head.yawDelta)
        audio.updateTravels(dt: step)
        notePhase(snapshot)
    }

    private func deliver(_ events: [EngineEvent]) {
        audio.play(events)
        haptics.play(events)
        for event in events {
            if case .announcement(let announcement) = event {
                speak(announcement)
            }
        }
    }

    private func notePhase(_ snapshot: CombatSnapshot) {
        let live: Bool
        if case .live = snapshot.phase { live = true } else { live = false }
        if live && !wasLive {
            speech.stopSpeaking(at: .immediate)
        }
        wasLive = live
        if case .finished = snapshot.phase {
            if !finished { finished = true }
        }
        let second = Int(snapshot.timeRemaining.rounded())
        guard second != lastAnnouncedSecond else { return }
        lastAnnouncedSecond = second
        switch snapshot.phase {
        case .announce(let round, let fighter):
            accessValue = "\(fighter.displayName). Round \(round)."
        case .live(let round, _):
            accessValue = "Round \(round). \(second) seconds."
        case .rest(let round, _):
            accessValue = "Rest after round \(round)."
        case .betweenBouts(let next):
            accessValue = "Next, \(next.displayName)."
        case .finished(let outcome):
            accessValue = spokenResult(outcome)
        }
    }

    private func speak(_ announcement: Announcement) {
        let line: String
        switch announcement {
        case .fightIntro(let fighter, let round):
            line = "\(fighter.displayName). Round \(words(round))."
        case .rest:
            line = "Rest."
        case .knockout(let winner):
            line = winner == .player ? "Knockout." : "You're down."
        case .decision(let winner, let player, let opponent):
            line = "Decision. \(spokenResult(.decision(winner: winner, playerScore: player, opponentScore: opponent)))"
        case .nextBout(let fighter):
            line = "Next. \(fighter.displayName)."
        }
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: line)
            return
        }
        let utterance = AVSpeechUtterance(string: line)
        utterance.rate = 0.46
        utterance.volume = 0.95
        utterance.preUtteranceDelay = 0.05
        speech.speak(utterance)
    }

    private func spokenResult(_ outcome: BoutOutcome) -> String {
        switch outcome {
        case .knockout(let winner):
            return winner == .player ? "Knockout." : "You're down."
        case .decision(let winner, let player, let opponent):
            let result: String
            switch winner {
            case .player: result = "You win."
            case .opponent: result = "You lose."
            case nil: result = "Draw."
            }
            return "\(result) \(words(player)), \(words(opponent))."
        }
    }

    private func words(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .spellOut
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }
}
