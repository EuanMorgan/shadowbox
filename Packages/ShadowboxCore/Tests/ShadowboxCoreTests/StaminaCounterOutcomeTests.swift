import XCTest
import ShadowboxCore

final class StaminaCounterOutcomeTests: XCTestCase {
    func testCleanSlipRefundsStaminaAndProbesSpendIt() {
        let jab = StrikeSpec.jabberJab
        let engine = oneShot(jab)
        _ = engine.stepFrames(1)
        for _ in 0..<3 {
            _ = engine.perform(.probeJab)
            _ = engine.stepFrames(4)
        }
        let drained = engine.playerStamina
        XCTAssertEqual(drained, 100 - CombatBalance.probeStaminaCost * 3, accuracy: 0.001, engine.debugSummary)
        var sawWindup = false
        for _ in 0..<40 {
            if engine.telegraph?.phase == .windup {
                sawWindup = true
                break
            }
            _ = engine.stepFrames(1)
        }
        XCTAssertTrue(sawWindup, engine.debugSummary)
        _ = engine.perform(.slipLeft)
        _ = engine.stepFrames(jab.windupFrames + jab.impactFrames)
        XCTAssertTrue(engine.outcomes().contains(.slipped), engine.debugSummary)
        XCTAssertEqual(
            engine.playerStamina,
            drained - CombatBalance.slipStaminaCost + CombatBalance.cleanSlipStaminaRefund,
            accuracy: 0.001
        )
    }

    func testStaminaClampsAndHeartbeatStartsWhenWindIsGone() {
        let engine = CombatEngine(
            config: quietConfig(roundDuration: 10),
            mode: .fighter(.jabber),
            seed: 1,
            brain: ScriptedBrain(patterns: [])
        )
        _ = engine.stepFrames(1)
        for _ in 0..<20 {
            _ = engine.perform(.probeJab)
            _ = engine.stepFrames(4)
        }
        XCTAssertEqual(engine.playerStamina, 0, accuracy: 0.001, engine.debugSummary)
        let events = engine.stepFrames(70)
        XCTAssertTrue(audioKinds(events).contains(.lowStaminaHeartbeat))
        XCTAssertTrue(hapticPatterns(events).contains(.lowStaminaHeartbeat))
        let beat = events.compactMap { event -> SpatialAudioCue? in
            if case .audio(let cue) = event, cue.kind == .lowStaminaHeartbeat { return cue }
            return nil
        }.first
        XCTAssertGreaterThan(beat?.cadence ?? 0, 0.5)
        XCTAssertGreaterThan(beat?.intensity ?? 0, 0.2)
    }

    func testBlockingAlsoSpendsBodyStamina() {
        let engine = oneShot(.jabberJab)
        _ = engine.stepFrames(1)
        _ = engine.perform(.guardStart)
        _ = engine.stepFrames(80)
        XCTAssertTrue(engine.outcomes().contains(.blocked), engine.debugSummary)
        XCTAssertLessThan(engine.playerStamina, 100)
        XCTAssertLessThan(engine.guardStamina, 100)
    }

    func testWindowCounterHitsHarderAndFasterThanAColdPunch() {
        let cross = StrikeSpec.jabberCross
        let sharp = oneShot(cross, config: quietConfig(roundDuration: 8))
        _ = sharp.stepFrames(cross.tellFrames)
        _ = sharp.perform(.slipRight)
        _ = sharp.stepFrames(cross.windupFrames + cross.impactFrames)
        XCTAssertGreaterThan(sharp.snapshot.counterWindow, 0.15)
        _ = sharp.perform(.counterLeft)
        _ = sharp.stepFrames(CombatBalance.fastCounterFrames)
        let bonus = sharp.log.first { $0.attacker == .player && $0.outcome == .counterLanded }
        XCTAssertEqual(bonus?.damage ?? 0, CombatBalance.windowCounterDamage, accuracy: 0.001, sharp.debugSummary)
        XCTAssertEqual(sharp.opponentHealth, 100 - CombatBalance.windowCounterDamage, accuracy: 0.001)
        XCTAssertTrue(sharp.log.contains { $0.outcome == .counterLanded && $0.time > 0 })

        let cold = oneShot(cross, config: quietConfig(roundDuration: 8))
        _ = cold.stepFrames(cross.totalFrames + 10)
        XCTAssertEqual(cold.snapshot.counterWindow, 0, accuracy: 0.001)
        let before = cold.frame
        _ = cold.perform(.counterLeft)
        _ = cold.stepFrames(CombatBalance.slowCounterFrames)
        let slow = cold.log.first { $0.attacker == .player && $0.outcome == .counterLanded }
        XCTAssertEqual(slow?.damage ?? 0, CombatBalance.coldCounterDamage, accuracy: 0.001, cold.debugSummary)
        XCTAssertGreaterThan(cold.frame - before, CombatBalance.fastCounterFrames)
        XCTAssertLessThan(bonus?.damage ?? 0, 100)
        XCTAssertGreaterThan(bonus?.damage ?? 0, slow?.damage ?? 0)

        let expired = oneShot(cross, config: quietConfig(roundDuration: 8))
        _ = expired.stepFrames(cross.tellFrames)
        _ = expired.perform(.slipRight)
        _ = expired.stepFrames(cross.windupFrames + cross.impactFrames + CombatBalance.counterWindowFrames + 2)
        XCTAssertEqual(expired.snapshot.counterWindow, 0, accuracy: 0.001, expired.debugSummary)
        _ = expired.perform(.counterRight)
        _ = expired.stepFrames(CombatBalance.slowCounterFrames)
        let late = expired.log.last { $0.attacker == .player && $0.outcome == .counterLanded }
        XCTAssertEqual(late?.damage ?? 0, CombatBalance.coldCounterDamage, accuracy: 0.001, expired.debugSummary)
    }

    func testWindowCounterPushesASwarmerOff() {
        let cross = StrikeSpec.jabberCross
        let engine = oneShot(cross, archetype: .swarmer, stepIn: 0.25, config: quietConfig())
        _ = engine.stepFrames(1)
        let closed = engine.distance
        XCTAssertEqual(closed, FighterArchetype.swarmer.startDistance - 0.25, accuracy: 0.001)
        _ = engine.stepFrames(cross.tellFrames - 1)
        _ = engine.perform(.slipRight)
        _ = engine.stepFrames(cross.windupFrames + cross.impactFrames)
        _ = engine.perform(.counterLeft)
        _ = engine.stepFrames(CombatBalance.fastCounterFrames)
        XCTAssertEqual(
            engine.distance,
            closed + CombatBalance.pushback,
            accuracy: 0.001,
            engine.debugSummary
        )
    }

    func testKnockoutStopsTheRound() {
        let cross = StrikeSpec.jabberCross
        let engine = oneShot(
            cross,
            config: quietConfig(playerHealth: 10, opponentHealth: 100)
        )
        _ = engine.stepFrames(cross.tellFrames + cross.windupFrames + cross.impactFrames + 2)
        XCTAssertEqual(engine.playerHealth, 0, accuracy: 0.001)
        if case .finished(.knockout(let winner)) = engine.snapshot.phase {
            XCTAssertEqual(winner, .opponent)
        } else {
            XCTFail(engine.debugSummary)
        }
        let frame = engine.frame
        _ = engine.stepFrames(30)
        XCTAssertEqual(engine.frame, frame + 30)
        XCTAssertEqual(engine.playerHealth, 0, accuracy: 0.001)
        XCTAssertEqual(engine.results.count, 1)
    }

    func testCounterCanKnockTheOpponentOut() {
        let cross = StrikeSpec.jabberCross
        let engine = oneShot(
            cross,
            config: quietConfig(roundDuration: 8, opponentHealth: 16)
        )
        _ = engine.stepFrames(cross.tellFrames)
        _ = engine.perform(.slipRight)
        _ = engine.stepFrames(cross.windupFrames + cross.impactFrames)
        _ = engine.perform(.counterLeft)
        _ = engine.stepFrames(CombatBalance.fastCounterFrames + 2)
        XCTAssertEqual(engine.opponentHealth, 0, accuracy: 0.001, engine.debugSummary)
        if case .finished(.knockout(let winner)) = engine.snapshot.phase {
            XCTAssertEqual(winner, .player)
        } else {
            XCTFail(engine.debugSummary)
        }
        XCTAssertTrue(engine.outcomes().contains(.counterLanded))
    }

    func testDecisionDrawWhenNobodyLands() {
        let engine = CombatEngine(
            config: quietConfig(roundDuration: 2, rounds: 1),
            mode: .fighter(.jabber),
            seed: 3,
            brain: ScriptedBrain(patterns: [])
        )
        let events = engine.stepFrames(180)
        if case .finished(.decision(let winner, let player, let opponent)) = engine.snapshot.phase {
            XCTAssertNil(winner)
            XCTAssertEqual(player, 10)
            XCTAssertEqual(opponent, 10)
        } else {
            XCTFail(engine.debugSummary)
        }
        XCTAssertEqual(audioKinds(events).filter { $0 == .bell }.count, 2)
        XCTAssertTrue(events.contains {
            if case .announcement(.fightIntro) = $0 { return true }
            return false
        })
        XCTAssertTrue(events.contains {
            if case .announcement(.decision) = $0 { return true }
            return false
        })
    }

    func testCleanCounterWinsTheRoundOnPoints() {
        let cross = StrikeSpec.jabberCross
        let engine = oneShot(cross, config: quietConfig(roundDuration: 4, rounds: 1))
        _ = engine.stepFrames(cross.tellFrames)
        _ = engine.perform(.slipRight)
        _ = engine.stepFrames(cross.windupFrames + cross.impactFrames)
        _ = engine.perform(.counterLeft)
        _ = engine.stepFrames(400)
        if case .finished(.decision(let winner, let player, let opponent)) = engine.snapshot.phase {
            XCTAssertEqual(winner, .player)
            XCTAssertEqual(player, 10)
            XCTAssertEqual(opponent, 8)
        } else {
            XCTFail(engine.debugSummary)
        }
    }

    func testTenSecondClapperFiresOncePerRound() {
        let engine = CombatEngine(
            config: quietConfig(roundDuration: 12, restDuration: 0, announceDuration: 0, rounds: 2),
            mode: .fighter(.jabber),
            seed: 1,
            brain: ScriptedBrain(patterns: [])
        )
        let early = engine.stepFrames(90)
        XCTAssertFalse(audioKinds(early).contains(.tenSecondClapper))
        let mid = engine.stepFrames(50)
        XCTAssertEqual(audioKinds(mid).filter { $0 == .tenSecondClapper }.count, 1)
        let rest = engine.stepFrames(1600)
        let total = audioKinds(early + mid + rest).filter { $0 == .tenSecondClapper }.count
        XCTAssertEqual(total, 2, "clappers \(total) \(engine.debugSummary)")
        if case .finished = engine.snapshot.phase {
        } else {
            XCTFail(engine.debugSummary)
        }
    }

    func testBreathingTracksHurt() {
        let calm = oneShot(.jabberJab)
        let calmBreath = firstBreath(calm.stepFrames(1))
        XCTAssertNotNil(calmBreath)
        XCTAssertGreaterThan(calmBreath?.cadence ?? 0, 0.3)
        XCTAssertGreaterThan(calmBreath?.position.z ?? 0, 0.5)

        let cross = StrikeSpec.jabberCross
        let hurt = oneShot(cross, config: quietConfig(roundDuration: 8))
        _ = hurt.stepFrames(cross.tellFrames)
        _ = hurt.perform(.slipRight)
        _ = hurt.stepFrames(cross.windupFrames + cross.impactFrames)
        _ = hurt.perform(.counterLeft)
        _ = hurt.stepFrames(CombatBalance.fastCounterFrames)
        XCTAssertLessThan(hurt.opponentHealth, 100)
        let later = firstBreath(hurt.stepFrames(CombatBalance.breathEvery + 2))
        XCTAssertGreaterThan(later?.pitch ?? 0, calmBreath?.pitch ?? 1)
        XCTAssertGreaterThan(later?.cadence ?? 0, calmBreath?.cadence ?? 1)
    }

    private func firstBreath(_ events: [EngineEvent]) -> SpatialAudioCue? {
        events.compactMap { event in
            if case .audio(let cue) = event, cue.kind == .breathing { return cue }
            return nil
        }.last
    }
}
