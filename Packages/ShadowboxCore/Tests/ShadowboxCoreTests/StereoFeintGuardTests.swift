import XCTest
import ShadowboxCore

final class StereoFeintGuardTests: XCTestCase {
    func testOrthodoxAndSouthpawMirrors() {
        let jabber = oneShot(StrikeSpec.jabberJab, archetype: .jabber)
        let jabberEvents = jabber.stepFrames(2)
        let jabberX = xPositions(jabberEvents, kind: .weightShift)
        XCTAssertFalse(jabberX.isEmpty)
        XCTAssertTrue(jabberX.allSatisfy { $0 < 0 }, "orthodox jab is the left ear")

        let cross = oneShot(StrikeSpec.jabberCross, archetype: .jabber)
        let crossX = xPositions(cross.stepFrames(2), kind: .weightShift)
        XCTAssertTrue(crossX.allSatisfy { $0 > 0 })

        let ghostJab = oneShot(StrikeSpec.ghostJab, archetype: .ghost)
        let ghostX = xPositions(ghostJab.stepFrames(2), kind: .weightShift)
        XCTAssertTrue(ghostX.allSatisfy { $0 > 0 }, "southpaw lead jab is the right ear")

        let ghostCross = oneShot(StrikeSpec.ghostCross, archetype: .ghost)
        let ghostCrossX = xPositions(ghostCross.stepFrames(2), kind: .weightShift)
        XCTAssertTrue(ghostCrossX.allSatisfy { $0 < 0 })

        XCTAssertEqual(FighterArchetype.jabber.stance, .orthodox)
        XCTAssertEqual(FighterArchetype.ghost.stance, .southpaw)
        XCTAssertEqual(StrikeSpec.jabberJab.hand, .left)
        XCTAssertEqual(StrikeSpec.ghostJab.hand, .right)
        XCTAssertEqual(StrikeSpec.ghostCross.hand, .left)
    }

    func testMatchingLaneSlipFollowsTheStereoTell() {
        let ghost = oneShot(StrikeSpec.ghostJab, archetype: .ghost)
        _ = ghost.stepFrames(StrikeSpec.ghostJab.tellFrames)
        _ = ghost.perform(.slipRight)
        _ = ghost.stepFrames(StrikeSpec.ghostJab.windupFrames + StrikeSpec.ghostJab.impactFrames)
        XCTAssertTrue(ghost.outcomes().contains(.slipped), ghost.debugSummary)

        let wrong = oneShot(StrikeSpec.ghostJab, archetype: .ghost)
        _ = wrong.stepFrames(StrikeSpec.ghostJab.tellFrames)
        _ = wrong.perform(.slipLeft)
        _ = wrong.stepFrames(StrikeSpec.ghostJab.windupFrames + StrikeSpec.ghostJab.impactFrames)
        XCTAssertTrue(wrong.outcomes().contains(.landed), wrong.debugSummary)
    }

    func testFeintHasNoWhooshAndWaitingIsSafe() {
        let feint = StrikeSpec.ghostFeint(hand: .right)
        let engine = oneShot(feint, archetype: .ghost)
        let events = engine.stepFrames(feint.tellFrames + feint.recoveryFrames + 8)
        let kinds = audioKinds(events)
        XCTAssertTrue(kinds.contains(.feintInhale))
        XCTAssertTrue(kinds.contains(.footworkScuff))
        XCTAssertFalse(kinds.contains(.gloveWhoosh))
        XCTAssertFalse(kinds.contains(.punchExhale))
        XCTAssertTrue(engine.outcomes().contains(.feintIgnored), engine.debugSummary)
        XCTAssertFalse(engine.outcomes().contains(.feintBaited))
        XCTAssertFalse(engine.outcomes().contains(.punishLanded))
        XCTAssertEqual(engine.playerHealth, 100, accuracy: 0.001)
    }

    func testBitingAFeintEatsTheDelayedHook() {
        let feint = StrikeSpec.ghostFeint(hand: .right)
        let engine = oneShot(feint, archetype: .ghost)
        _ = engine.stepFrames(8)
        _ = engine.perform(.slipRight)
        XCTAssertTrue(engine.isOffBalance, engine.debugSummary)
        XCTAssertTrue(engine.outcomes().contains(.feintBaited))
        _ = engine.perform(.slipLeft)
        _ = engine.stepFrames(80)
        let punish = engine.log.first { $0.outcome == .punishLanded }
        XCTAssertNotNil(punish, engine.debugSummary)
        XCTAssertEqual(punish?.hand, .left, "the hook comes back from the other side")
        XCTAssertEqual(punish?.lane, .left)
        XCTAssertGreaterThan(punish?.damage ?? 0, 10)
        XCTAssertLessThan(engine.playerHealth, 90)
    }

    func testDuckOnAFeintIsAlsoABite() {
        let feint = StrikeSpec.ghostFeint(hand: .left)
        let engine = oneShot(feint, archetype: .ghost)
        _ = engine.stepFrames(6)
        _ = engine.perform(.duck)
        _ = engine.stepFrames(80)
        XCTAssertTrue(engine.outcomes().contains(.feintBaited), engine.debugSummary)
        XCTAssertTrue(engine.outcomes().contains(.punishLanded))
    }

    func testProbeChecksAFeint() {
        let feint = StrikeSpec.ghostFeint(hand: .right)
        let engine = oneShot(feint, archetype: .ghost)
        _ = engine.stepFrames(8)
        _ = engine.perform(.probeJab)
        _ = engine.stepFrames(80)
        XCTAssertTrue(engine.outcomes().contains(.feintChecked), engine.debugSummary)
        XCTAssertFalse(engine.outcomes().contains(.feintBaited))
        XCTAssertFalse(engine.outcomes().contains(.punishLanded))
        XCTAssertEqual(engine.playerHealth, 100, accuracy: 0.001)
        XCTAssertEqual(engine.opponentHealth, 100 - CombatBalance.probeDamage, accuracy: 0.001)
        XCTAssertFalse(engine.isOffBalance)
    }

    func testGuardDoesNotBiteAFeint() {
        let feint = StrikeSpec.ghostFeint(hand: .right)
        let engine = oneShot(feint, archetype: .ghost)
        _ = engine.stepFrames(1)
        _ = engine.perform(.guardStart)
        _ = engine.stepFrames(feint.totalFrames + 10)
        XCTAssertTrue(engine.outcomes().contains(.feintIgnored), engine.debugSummary)
        XCTAssertFalse(engine.outcomes().contains(.feintBaited))
        XCTAssertFalse(engine.outcomes().contains(.punishLanded))
        XCTAssertEqual(engine.playerHealth, 100, accuracy: 0.001)
    }

    func testPatientSlipAfterTheFeintCatchesTheRealJab() {
        let engine = scripted(
            .ghost,
            steps: [
                PatternStep(delayFrames: 0, strike: .ghostFeint(hand: .right)),
                PatternStep(delayFrames: 14, strike: .ghostJab)
            ]
        )
        var slipped = false
        for _ in 0..<500 {
            _ = engine.stepFrames(1)
            if !slipped, let telegraph = engine.telegraph, !telegraph.feint, telegraph.phase == .windup {
                let action: PlayerAction = telegraph.lane == .right ? .slipRight : .slipLeft
                _ = engine.perform(action)
                slipped = true
                _ = engine.stepFrames(telegraph.kind == .jab ? 20 : 20)
            }
        }
        XCTAssertTrue(slipped, engine.debugSummary)
        XCTAssertTrue(engine.outcomes().contains(.slipped), engine.debugSummary)
        XCTAssertFalse(engine.outcomes().contains(.feintBaited))
        XCTAssertFalse(engine.outcomes().contains(.punishLanded))
    }

    func testShellingUpBreaksUnderASwarmerFlurry() {
        let body = { (hand: Hand, tell: Int) in StrikeSpec.swarmerBody(hand: hand, tellFrames: tell) }
        let engine = scripted(
            .swarmer,
            steps: [
                PatternStep(delayFrames: 0, strike: body(.left, 14)),
                PatternStep(delayFrames: 4, strike: body(.right, 10)),
                PatternStep(delayFrames: 4, strike: body(.left, 10)),
                PatternStep(delayFrames: 4, strike: body(.right, 10))
            ]
        )
        _ = engine.stepFrames(1)
        _ = engine.perform(.guardStart)
        let events = engine.stepFrames(400)
        let blocked = engine.log.filter { $0.outcome == .blocked }
        XCTAssertEqual(blocked.count, 3, engine.debugSummary)
        XCTAssertTrue(engine.outcomes().contains(.guardBroken), engine.debugSummary)
        XCTAssertFalse(engine.snapshot.isGuarding)
        XCTAssertEqual(engine.guardStamina, 0, accuracy: 0.001)
        XCTAssertTrue(audioKinds(events).contains(.guardThud))
        XCTAssertTrue(audioKinds(events).contains(.guardBreak))
        XCTAssertTrue(hapticPatterns(events).contains(.blockedThud))
        XCTAssertTrue(hapticPatterns(events).contains(.guardBreak))
        let chip = body(.left, 14).damage * CombatBalance.blockDamageScale
        let full = body(.left, 14).damage
        XCTAssertEqual(engine.playerHealth, 100 - (chip * 3 + full), accuracy: 0.02)
    }

    func testJabberOneTwoDoesNotBreakAFreshGuard() {
        let engine = scripted(
            steps: [
                PatternStep(delayFrames: 0, strike: .jabberJab),
                PatternStep(delayFrames: 8, strike: .jabberCross)
            ]
        )
        _ = engine.stepFrames(1)
        _ = engine.perform(.guardStart)
        _ = engine.stepFrames(200)
        XCTAssertEqual(engine.log.filter { $0.outcome == .blocked }.count, 2, engine.debugSummary)
        XCTAssertFalse(engine.outcomes().contains(.guardBroken))
        XCTAssertTrue(engine.snapshot.isGuarding)
        XCTAssertGreaterThan(engine.guardStamina, 40)
        let open = scripted(
            steps: [
                PatternStep(delayFrames: 0, strike: .jabberJab),
                PatternStep(delayFrames: 8, strike: .jabberCross)
            ]
        )
        _ = open.stepFrames(200)
        XCTAssertLessThan(engine.playerHealth, 100)
        XCTAssertGreaterThan(engine.playerHealth, open.playerHealth + 8)
    }

    private func xPositions(_ events: [EngineEvent], kind: AudioCueKind) -> [Double] {
        events.compactMap {
            if case .audio(let cue) = $0, cue.kind == kind { return cue.position.x }
            return nil
        }
    }
}

extension CombatEngine {
    var isOffBalance: Bool { snapshot.isOffBalance }
}
