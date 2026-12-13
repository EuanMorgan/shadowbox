import XCTest
import ShadowboxCore

func quietConfig(
    roundDuration: Double = 30,
    restDuration: Double = 0,
    announceDuration: Double = 0,
    betweenBoutDuration: Double = 0,
    rounds: Int = 1,
    playerHealth: Double = 100,
    opponentHealth: Double = 100,
    playerStamina: Double = 100,
    guardStamina: Double = 100,
    staminaRegen: Double = 0,
    guardRegen: Double = 0,
    openingDelay: Double = 0
) -> BoutConfig {
    BoutConfig(
        roundDuration: roundDuration,
        restDuration: restDuration,
        announceDuration: announceDuration,
        betweenBoutDuration: betweenBoutDuration,
        rounds: rounds,
        playerHealth: playerHealth,
        opponentHealth: opponentHealth,
        playerStamina: playerStamina,
        guardStamina: guardStamina,
        staminaRegen: staminaRegen,
        guardRegen: guardRegen,
        openingDelay: openingDelay
    )
}

func scripted(
    _ archetype: FighterArchetype = .jabber,
    steps: [PatternStep],
    stepIn: Double = 0,
    gap: Int = 240,
    config: BoutConfig? = nil,
    seed: UInt64 = 1
) -> CombatEngine {
    let pattern = AttackPattern(steps: steps, gapAfterFrames: gap, stepIn: stepIn)
    return CombatEngine(
        config: config ?? quietConfig(),
        mode: .fighter(archetype),
        seed: seed,
        brain: ScriptedBrain(patterns: [pattern])
    )
}

func oneShot(
    _ spec: StrikeSpec,
    archetype: FighterArchetype = .jabber,
    delay: Int = 0,
    stepIn: Double = 0,
    config: BoutConfig? = nil
) -> CombatEngine {
    scripted(
        archetype,
        steps: [PatternStep(delayFrames: delay, strike: spec)],
        stepIn: stepIn,
        config: config
    )
}

func audioKinds(_ events: [EngineEvent]) -> [AudioCueKind] {
    events.compactMap {
        if case .audio(let cue) = $0 { return cue.kind }
        return nil
    }
}

func hapticPatterns(_ events: [EngineEvent]) -> [HapticPattern] {
    events.compactMap {
        if case .haptic(let cue) = $0 { return cue.pattern }
        return nil
    }
}

extension CombatEngine {
    func outcomes() -> [HitOutcome] { log.map(\.outcome) }
}
