import XCTest
import ShadowboxCore

final class TimingWindowTests: XCTestCase {
    func testTellEndsAsWindupBegins() {
        let jab = StrikeSpec.jabberJab
        let engine = oneShot(jab)
        let events = engine.stepFrames(jab.tellFrames)
        XCTAssertEqual(engine.telegraph?.phase, .windup, engine.debugSummary)
        XCTAssertTrue(audioKinds(events).contains(.weightShift))
        XCTAssertTrue(audioKinds(events).contains(.footworkScuff))
        XCTAssertFalse(audioKinds(events).contains(.gloveWhoosh))
    }

    func testWhooshIsTheSlipCue() {
        let jab = StrikeSpec.jabberJab
        let engine = oneShot(jab)
        _ = engine.stepFrames(jab.tellFrames)
        let windup = engine.stepFrames(1)
        XCTAssertTrue(audioKinds(windup).contains(.gloveWhoosh))
        XCTAssertTrue(audioKinds(windup).contains(.punchExhale))
        XCTAssertTrue(audioKinds(windup).contains(.punchWindup))
        let whoosh = windup.compactMap { event -> SpatialAudioCue? in
            if case .audio(let cue) = event, cue.kind == .gloveWhoosh { return cue }
            return nil
        }.first
        XCTAssertNotNil(whoosh?.travelTo)
        XCTAssertGreaterThan(whoosh?.travelDuration ?? 0, 0)
        XCTAssertLessThan(whoosh?.position.x ?? 1, 0)
    }

    func testSlipOnTheWhooshEvadesAStraight() {
        let jab = StrikeSpec.jabberJab
        let engine = oneShot(jab)
        _ = engine.stepFrames(jab.tellFrames)
        XCTAssertEqual(engine.perform(.slipLeft).count, 0)
        _ = engine.stepFrames(jab.windupFrames + jab.impactFrames)
        XCTAssertTrue(engine.outcomes().contains(.slipped), engine.debugSummary)
        XCTAssertEqual(engine.playerHealth, 100, accuracy: 0.001)
        XCTAssertGreaterThan(engine.snapshot.counterWindow, 0)
        XCTAssertTrue(engine.log.contains { $0.outcome == .slipped && $0.lane == .left && $0.positionX < 0 })
    }

    func testEarlySlipMissesTheJab() {
        let jab = StrikeSpec.jabberJab
        let engine = oneShot(jab)
        _ = engine.stepFrames(1)
        _ = engine.perform(.slipLeft)
        _ = engine.stepFrames(jab.tellFrames + jab.windupFrames + jab.impactFrames)
        XCTAssertTrue(engine.outcomes().contains(.landed), engine.debugSummary)
        XCTAssertFalse(engine.outcomes().contains(.slipped))
        XCTAssertEqual(engine.snapshot.counterWindow, 0, accuracy: 0.001)
        XCTAssertEqual(engine.playerHealth, 100 - jab.damage, accuracy: 0.001)
        XCTAssertTrue(engine.log.contains { $0.outcome == .landed && $0.kind == .jab })
    }

    func testLateSlipAfterImpactDoesNotSaveYou() {
        let jab = StrikeSpec.jabberJab
        let engine = oneShot(jab)
        _ = engine.stepFrames(jab.tellFrames + jab.windupFrames + jab.impactFrames)
        XCTAssertTrue(engine.outcomes().contains(.landed), engine.debugSummary)
        _ = engine.perform(.slipLeft)
        XCTAssertEqual(engine.snapshot.counterWindow, 0, accuracy: 0.001)
        XCTAssertEqual(engine.playerHealth, 100 - jab.damage, accuracy: 0.001)
    }

    func testWrongWaySlipEatsTheStraight() {
        let cross = StrikeSpec.jabberCross
        let engine = oneShot(cross)
        _ = engine.stepFrames(cross.tellFrames)
        _ = engine.perform(.slipLeft)
        _ = engine.stepFrames(cross.windupFrames + cross.impactFrames)
        XCTAssertTrue(engine.outcomes().contains(.landed), engine.debugSummary)
        XCTAssertEqual(engine.snapshot.counterWindow, 0, accuracy: 0.001)
        XCTAssertEqual(engine.playerHealth, 100 - cross.damage, accuracy: 0.001)
    }

    func testSlipAwayFromHookAndDuckBothEvade() {
        let hook = StrikeSpec.jabberHook
        let away = oneShot(hook)
        _ = away.stepFrames(hook.tellFrames)
        _ = away.perform(.slipRight)
        _ = away.stepFrames(hook.windupFrames + hook.impactFrames)
        XCTAssertTrue(away.outcomes().contains(.slipped), away.debugSummary)
        XCTAssertEqual(away.playerHealth, 100, accuracy: 0.001)
        XCTAssertGreaterThan(away.snapshot.counterWindow, 0)

        let under = oneShot(hook)
        _ = under.stepFrames(hook.tellFrames)
        _ = under.perform(.duck)
        _ = under.stepFrames(hook.windupFrames + hook.impactFrames)
        XCTAssertTrue(under.outcomes().contains(.ducked), under.debugSummary)
        XCTAssertEqual(under.playerHealth, 100, accuracy: 0.001)
        XCTAssertEqual(under.snapshot.counterWindow, 0, accuracy: 0.001, "a duck avoids the hook and does not open the counter window")
    }

    func testSlippingIntoAHookIsPunished() {
        let hook = StrikeSpec.jabberHook
        let engine = oneShot(hook)
        _ = engine.stepFrames(hook.tellFrames)
        _ = engine.perform(.slipLeft)
        _ = engine.stepFrames(hook.windupFrames + hook.impactFrames)
        let hit = engine.log.first { $0.outcome == .slippedIntoHook }
        XCTAssertNotNil(hit, engine.debugSummary)
        XCTAssertEqual(hit?.damage ?? 0, hook.damage * CombatBalance.intoHookScale, accuracy: 0.001)
        XCTAssertEqual(engine.playerHealth, 100 - hook.damage * CombatBalance.intoHookScale, accuracy: 0.001)
        XCTAssertEqual(engine.snapshot.counterWindow, 0, accuracy: 0.001)
        XCTAssertLessThan(engine.playerHealth, 100 - hook.damage)
    }

    func testDuckDoesNotEvadeAJab() {
        let jab = StrikeSpec.jabberJab
        let engine = oneShot(jab)
        _ = engine.stepFrames(jab.tellFrames)
        _ = engine.perform(.duck)
        _ = engine.stepFrames(jab.windupFrames + jab.impactFrames)
        XCTAssertTrue(engine.outcomes().contains(.landed), engine.debugSummary)
        XCTAssertEqual(engine.playerHealth, 100 - jab.damage, accuracy: 0.001)
    }

    func testDuckEvadesUppercutOnlyWhenYouAreNotSpamming() {
        let upper = StrikeSpec.uppercut
        let single = oneShot(upper)
        _ = single.stepFrames(upper.tellFrames)
        _ = single.perform(.duck)
        _ = single.stepFrames(upper.windupFrames + upper.impactFrames)
        let first = single.log.first { $0.outcome == .duckedIntoUppercut }
        XCTAssertEqual(first?.damage ?? -1, upper.damage, accuracy: 0.001, single.debugSummary)

        let slipped = oneShot(upper)
        _ = slipped.stepFrames(upper.tellFrames)
        _ = slipped.perform(.slipRight)
        _ = slipped.stepFrames(upper.windupFrames + upper.impactFrames)
        XCTAssertTrue(slipped.outcomes().contains(.slipped), slipped.debugSummary)
        XCTAssertEqual(slipped.playerHealth, 100, accuracy: 0.001)
    }

    func testSecondDuckInsideTheWindowEatsAHeavierUppercut() {
        let upper = StrikeSpec.uppercut
        let engine = scripted(
            steps: [
                PatternStep(delayFrames: 0, strike: upper),
                PatternStep(delayFrames: 8, strike: upper)
            ]
        )
        var ducked = 0
        var latched = false
        for _ in 0..<600 {
            _ = engine.stepFrames(1)
            if engine.telegraph?.phase == .tell {
                latched = false
            }
            if !latched, let telegraph = engine.telegraph, telegraph.kind == .uppercut, telegraph.phase == .windup {
                _ = engine.perform(.duck)
                latched = true
                ducked += 1
            }
        }
        XCTAssertEqual(ducked, 2, engine.debugSummary)
        let hits = engine.log.filter { $0.outcome == .duckedIntoUppercut }
        XCTAssertEqual(hits.count, 2, engine.debugSummary)
        XCTAssertEqual(hits[0].damage, upper.damage, accuracy: 0.001)
        XCTAssertEqual(hits[1].damage, upper.damage * CombatBalance.duckSpamScale, accuracy: 0.001)
    }

    func testProbeInterruptsASlowCrossButNotAJab() {
        let cross = StrikeSpec.jabberCross
        let stuffed = oneShot(cross)
        _ = stuffed.stepFrames(cross.tellFrames + 2)
        XCTAssertEqual(stuffed.telegraph?.phase, .windup)
        _ = stuffed.perform(.probeJab)
        _ = stuffed.stepFrames(cross.windupFrames + cross.impactFrames)
        XCTAssertTrue(stuffed.outcomes().contains(.interrupted), stuffed.debugSummary)
        XCTAssertEqual(stuffed.playerHealth, 100, accuracy: 0.001)
        XCTAssertEqual(stuffed.opponentHealth, 100 - CombatBalance.probeInterruptDamage, accuracy: 0.001)

        let jab = StrikeSpec.jabberJab
        let through = oneShot(jab)
        _ = through.stepFrames(jab.tellFrames + 2)
        _ = through.perform(.probeJab)
        _ = through.stepFrames(jab.windupFrames + jab.impactFrames)
        XCTAssertTrue(through.outcomes().contains(.landed), through.debugSummary)
        XCTAssertFalse(through.outcomes().contains(.interrupted))
        XCTAssertEqual(through.playerHealth, 100 - jab.damage, accuracy: 0.001)
    }
}
