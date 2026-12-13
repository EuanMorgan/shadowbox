import XCTest
import ShadowboxCore

final class ArchetypeDeterminismTests: XCTestCase {
    func testJabberTeachesTheOneTwoAndStaysOrthodox() {
        var brain = ArchetypeBrain(archetype: .jabber)
        var rng = SeededRNG(seed: 7)
        let ctx = BrainContext(playerGuarding: false, recentDucks: 0, distance: 1.25, opponentHurt: 0)
        var sawCrossAfterJab = false
        var sawHook = false
        for _ in 0..<40 {
            let pattern = brain.nextPattern(ctx: ctx, rng: &rng)
            XCTAssertEqual(pattern?.stepIn, 0)
            let steps = pattern?.steps ?? []
            for step in steps {
                XCTAssertFalse(step.strike.feint)
                switch step.strike.kind {
                case .jab:
                    XCTAssertEqual(step.strike.hand, .left)
                    XCTAssertEqual(step.strike.lane, .left)
                case .cross:
                    XCTAssertEqual(step.strike.hand, .right)
                case .hook:
                    XCTAssertEqual(step.strike.hand, .left)
                    sawHook = true
                default:
                    XCTFail("jabber threw \(step.strike.kind)")
                }
            }
            if steps.count >= 2, steps[0].strike.kind == .jab, steps[1].strike.kind == .cross {
                sawCrossAfterJab = true
            }
        }
        XCTAssertTrue(sawCrossAfterJab)
        XCTAssertTrue(sawHook)
    }

    func testSwarmerStepsInAndBodyShotsAShell() {
        var brain = ArchetypeBrain(archetype: .swarmer)
        var rng = SeededRNG(seed: 2)
        let shell = BrainContext(playerGuarding: true, recentDucks: 0, distance: 1.5, opponentHurt: 0)
        let pattern = brain.nextPattern(ctx: shell, rng: &rng)
        XCTAssertGreaterThan(pattern?.stepIn ?? 0, 0)
        let steps = pattern?.steps ?? []
        XCTAssertGreaterThanOrEqual(steps.filter { $0.strike.target == .body }.count, 3)
        XCTAssertTrue(steps.contains { $0.strike.hand == .left })
        XCTAssertTrue(steps.contains { $0.strike.hand == .right })
        XCTAssertTrue(steps.allSatisfy { $0.strike.guardDrain >= 22 || $0.strike.target == .head })

        let open = BrainContext(playerGuarding: false, recentDucks: 0, distance: 1.5, opponentHurt: 0)
        let loose = brain.nextPattern(ctx: open, rng: &rng)
        XCTAssertGreaterThan(loose?.stepIn ?? 0, 0)
        let hands = Set((loose?.steps ?? []).map(\.strike.hand))
        XCTAssertEqual(hands, [.left, .right])

        let ducks = BrainContext(playerGuarding: false, recentDucks: 2, distance: 1.2, opponentHurt: 0)
        let answer = brain.nextPattern(ctx: ducks, rng: &rng)
        XCTAssertTrue(answer?.steps.contains { $0.strike.kind == .uppercut } ?? false)
    }

    func testGhostIsASouthpawWhoFeints() {
        var brain = ArchetypeBrain(archetype: .ghost)
        var rng = SeededRNG(seed: 11)
        let ctx = BrainContext(playerGuarding: false, recentDucks: 0, distance: 1.25, opponentHurt: 0)
        var feints = 0
        var realJabs = 0
        for _ in 0..<40 {
            let pattern = brain.nextPattern(ctx: ctx, rng: &rng)
            XCTAssertEqual(pattern?.stepIn, 0)
            for step in pattern?.steps ?? [] {
                if step.strike.feint {
                    feints += 1
                }
                if step.strike.kind == .jab && !step.strike.feint {
                    XCTAssertEqual(step.strike.hand, .right)
                    XCTAssertEqual(step.strike.lane, .right)
                    realJabs += 1
                }
                if step.strike.kind == .cross && !step.strike.feint {
                    XCTAssertEqual(step.strike.hand, .left)
                    XCTAssertEqual(step.strike.lane, .left)
                }
            }
        }
        XCTAssertGreaterThan(feints, 8)
        XCTAssertGreaterThan(realJabs, 0)
    }

    func testSwarmerClosesDistanceInALiveRound() {
        let engine = CombatEngine(
            config: quietConfig(roundDuration: 12, playerHealth: 400, opponentHealth: 400),
            mode: .fighter(.swarmer),
            seed: 5
        )
        let start = engine.distance
        _ = engine.stepFrames(CombatClock.frames(seconds: 8))
        XCTAssertLessThan(engine.distance, start - 0.2, engine.debugSummary)
        XCTAssertGreaterThanOrEqual(engine.distance, FighterArchetype.swarmer.minDistance - 0.001)
    }

    func testJabberHoldsTheRange() {
        let engine = CombatEngine(
            config: quietConfig(roundDuration: 8, playerHealth: 400),
            mode: .fighter(.jabber),
            seed: 4
        )
        _ = engine.stepFrames(CombatClock.frames(seconds: 5))
        XCTAssertEqual(engine.distance, FighterArchetype.jabber.startDistance, accuracy: 0.001)
    }

    func testSameSeedReplaysTheSameBout() {
        func run(_ seed: UInt64) -> [EngineEvent] {
            let engine = CombatEngine(
                config: quietConfig(roundDuration: 6, announceDuration: 0.5, rounds: 1, openingDelay: 0.4),
                mode: .fighter(.jabber),
                seed: seed
            )
            return engine.stepFrames(500)
        }
        let a = run(42)
        let b = run(42)
        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, run(99))
        XCTAssertFalse(a.isEmpty)
    }

    func testGauntletOrderIsJabberSwarmerGhost() {
        let engine = CombatEngine(
            config: quietConfig(
                roundDuration: 1,
                rounds: 1,
                playerHealth: 500,
                opponentHealth: 500
            ),
            mode: .gauntlet,
            seed: 8
        )
        _ = engine.stepFrames(400)
        if case .finished = engine.snapshot.phase {
        } else {
            XCTFail(engine.debugSummary)
        }
        XCTAssertEqual(engine.results.map(\.fighter), [.jabber, .swarmer, .ghost])
    }

    func testScriptedQueueAdvances() {
        let engine = CombatEngine(
            config: quietConfig(roundDuration: 20),
            mode: .fighter(.jabber),
            seed: 1,
            brain: ScriptedBrain(patterns: [
                AttackPattern(
                    steps: [PatternStep(delayFrames: 0, strike: .jabberJab)],
                    gapAfterFrames: 10,
                    stepIn: 0
                ),
                AttackPattern(
                    steps: [PatternStep(delayFrames: 0, strike: .jabberCross)],
                    gapAfterFrames: 10,
                    stepIn: 0
                )
            ])
        )
        _ = engine.stepFrames(400)
        XCTAssertTrue(engine.log.contains { $0.kind == .jab && $0.attacker == .opponent })
        XCTAssertTrue(engine.log.contains { $0.kind == .cross && $0.attacker == .opponent }, engine.debugSummary)
    }

    func testCueCatalogueIsEmittedByTheEngine() {
        var seen = Set<AudioCueKind>()
        let fight = CombatEngine(
            config: quietConfig(roundDuration: 12, rounds: 1, playerHealth: 80, opponentHealth: 80, playerStamina: 20),
            mode: .fighter(.ghost),
            seed: 21
        )
        seen.formUnion(audioKinds(fight.stepFrames(CombatClock.frames(seconds: 12))))
        XCTAssertTrue(seen.contains(.breathing))
        XCTAssertTrue(seen.contains(.bell))
        XCTAssertTrue(seen.contains(.tenSecondClapper))
        XCTAssertTrue(seen.contains(.feintInhale) || seen.contains(.weightShift))
        XCTAssertTrue(seen.contains(.lowStaminaHeartbeat))
    }
}
