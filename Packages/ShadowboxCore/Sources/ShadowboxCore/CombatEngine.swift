/// Fixed-step bout. `tick(dt:)` subdivides display time; tests call `stepFrames`.
///
/// Reading a punch: the tell (scuff, weight shift, or a feint inhale) is information.
/// The whoosh is the slip. Slip toward a straight. Slip away from a hook, or duck it.
/// A feint never whooshes — slipping it plants you for a counter hook.
/// A clean slip opens a short counter window and gives wind back.
public final class CombatEngine {
    public let config: BoutConfig
    public let mode: BoutMode
    public let seed: UInt64

    public private(set) var frame = 0
    public private(set) var playerHealth: Double
    public private(set) var playerStamina: Double
    public private(set) var guardStamina: Double
    public private(set) var opponentHealth: Double
    public private(set) var opponentStamina: Double
    public private(set) var distance: Double
    public private(set) var log: [StrikeResolution] = []
    public private(set) var results: [BoutResult] = []

    private let playerHealthMax: Double
    private let opponentHealthMax: Double
    private let playerStaminaMax: Double
    private let guardStaminaMax: Double
    private var rng: SeededRNG
    private var brain: any OpponentBrain
    private let ownsDefaultBrain: Bool

    private var archetype: FighterArchetype
    private var gauntletIndex = 0
    private var roundIndex = 1
    private var phase: Phase = .announce
    private var announceLeft = 0
    private var restLeft = 0
    private var betweenLeft = 0
    private var introSent = false
    private var roundElapsed = 0
    private var roundBudget = 1
    private var clapperFired = false
    private var roundDealt = 0.0
    private var roundTaken = 0.0
    private var totalDealt = 0.0
    private var totalTaken = 0.0
    private var roundScores: [(Int, Int)] = []
    private var outcome: BoutOutcome?
    private var breathCooldown = 0
    private var heartbeatCooldown = 0

    private var guarding = false
    private var slip: ActiveWindow?
    private var duck: ActiveWindow?
    private var duckIsSpam = false
    private var lastDuckFrame = -1_000
    private var duckHistory: [Int] = []
    private var offBalanceUntil = -1
    private var staggerUntil = -1
    private var counterWindowUntil = -1
    private var actionLockUntil = -1
    private var pendingPunch: PendingPunch?
    private var attack: LiveAttack?
    private var queue: [PatternStep] = []
    private var heldStep: PatternStep?
    private var delayLeft = 0
    private var idleFrames = 0
    private var gapAfter = 24
    private var scheduledPunish: (frame: Int, spec: StrikeSpec)?

    public init(
        config: BoutConfig = BoutConfig(),
        mode: BoutMode,
        seed: UInt64,
        brain: (any OpponentBrain)? = nil
    ) {
        self.config = config
        self.mode = mode
        self.seed = seed
        self.rng = SeededRNG(seed: seed)
        let first = mode.openingFighter
        self.archetype = first
        self.ownsDefaultBrain = brain == nil
        self.brain = brain ?? ArchetypeBrain(archetype: first)
        self.playerHealthMax = max(1, config.playerHealth)
        self.opponentHealthMax = max(1, config.opponentHealth)
        self.playerStaminaMax = max(1, config.playerStamina)
        self.guardStaminaMax = max(1, config.guardStamina)
        self.playerHealth = config.playerHealth
        self.playerStamina = config.playerStamina
        self.guardStamina = config.guardStamina
        self.opponentHealth = config.opponentHealth
        self.opponentStamina = 100
        self.distance = first.startDistance
        self.roundBudget = max(1, CombatClock.frames(seconds: config.roundDuration))
        self.announceLeft = CombatClock.frames(seconds: config.announceDuration)
    }

    public var snapshot: CombatSnapshot {
        CombatSnapshot(
            phase: publicPhase,
            fighter: archetype,
            round: roundIndex,
            rounds: config.rounds,
            timeRemaining: timeRemaining,
            playerHealth: playerHealth,
            playerStamina: playerStamina,
            guardStamina: guardStamina,
            opponentHealth: opponentHealth,
            opponentStamina: opponentStamina,
            opponentHurt: opponentHurt,
            opponentPosition: headPosition,
            isGuarding: guarding,
            counterWindow: counterWindowRemaining,
            isOffBalance: frame <= offBalanceUntil,
            distance: distance,
            outcome: outcome
        )
    }

    public var telegraph: Telegraph? {
        guard let attack else { return nil }
        return Telegraph(
            kind: attack.spec.kind,
            hand: attack.spec.hand,
            lane: attack.spec.lane,
            target: attack.spec.target,
            feint: attack.spec.feint,
            punish: attack.spec.punish,
            phase: phase(of: attack)
        )
    }

    public func tick(dt: Double) -> [EngineEvent] {
        guard dt > 0 else { return [] }
        accumulator += min(dt, 0.05)
        var events: [EngineEvent] = []
        var steps = 0
        while accumulator + 1e-9 >= CombatClock.step && steps < 4 {
            events.append(contentsOf: stepFrame())
            accumulator -= CombatClock.step
            steps += 1
        }
        if steps == 4 { accumulator = 0 }
        return events
    }

    @discardableResult
    public func stepFrames(_ count: Int) -> [EngineEvent] {
        var events: [EngineEvent] = []
        if count > 0 {
            for _ in 0..<count {
                events.append(contentsOf: stepFrame())
            }
        }
        return events
    }

    @discardableResult
    public func perform(_ action: PlayerAction) -> [EngineEvent] {
        guard phase == .live else { return [] }
        guard frame > staggerUntil else { return [] }
        var events: [EngineEvent] = []
        switch action {
        case .slipLeft:
            trySlip(.left, into: &events)
        case .slipRight:
            trySlip(.right, into: &events)
        case .duck:
            tryDuck(into: &events)
        case .guardStart:
            guarding = true
        case .guardEnd:
            guarding = false
        case .counterLeft:
            tryCounter(.left, into: &events)
        case .counterRight:
            tryCounter(.right, into: &events)
        case .probeJab:
            tryProbe(into: &events)
        }
        clampPools()
        return events
    }

    public var debugSummary: String {
        let outcomes = log.map(\.outcome.rawValue).joined(separator: ",")
        return "frame=\(frame) phase=\(publicPhase) hp=\(playerHealth) opp=\(opponentHealth) stam=\(playerStamina) guard=\(guardStamina) dist=\(distance) off=\(frame <= offBalanceUntil) window=\(counterWindowRemaining) log=[\(outcomes)]"
    }

    // MARK: - Clock

    private var accumulator = 0.0

    private enum Phase {
        case announce
        case live
        case rest
        case between
        case finished
    }

    private struct ActiveWindow {
        var lane: Lane
        var start: Int
        var end: Int
    }

    private struct PendingPunch {
        var framesLeft: Int
        var damage: Double
        var hand: Hand
        var windowed: Bool
        var probe: Bool
    }

    private struct LiveAttack {
        var spec: StrikeSpec
        var startFrame: Int
        var age: Int
        var resolved: Bool
    }

    private var publicPhase: BoutPhase {
        switch phase {
        case .announce:
            return .announce(round: roundIndex, fighter: archetype)
        case .live:
            return .live(round: roundIndex, fighter: archetype)
        case .rest:
            return .rest(afterRound: roundIndex, fighter: archetype)
        case .between:
            let nextIndex = min(gauntletIndex + 1, FighterArchetype.gauntletOrder.count - 1)
            return .betweenBouts(next: FighterArchetype.gauntletOrder[nextIndex])
        case .finished:
            return .finished(outcome ?? .decision(winner: nil, playerScore: 0, opponentScore: 0))
        }
    }

    private var timeRemaining: Double {
        let left = max(0, roundBudget - roundElapsed)
        return CombatClock.seconds(frames: left)
    }

    private var counterWindowRemaining: Double {
        guard frame < counterWindowUntil else { return 0 }
        return CombatClock.seconds(frames: counterWindowUntil - frame)
    }

    private var opponentHurt: Double {
        1 - (opponentHealth / opponentHealthMax)
    }

    private var headPosition: Vec3 {
        Vec3(x: archetype.stanceX, y: 1.58, z: distance)
    }

    private func stepFrame() -> [EngineEvent] {
        frame += 1
        var events: [EngineEvent] = []
        collapseEmptyPhases(into: &events)
        switch phase {
        case .announce:
            tickAnnounce(into: &events)
        case .live:
            tickLive(into: &events)
        case .rest:
            tickCorner(into: &events)
            restLeft -= 1
        case .between:
            if !introSent {
                let nextIndex = min(gauntletIndex + 1, FighterArchetype.gauntletOrder.count - 1)
                events.append(.announcement(.nextBout(FighterArchetype.gauntletOrder[nextIndex])))
                introSent = true
            }
            tickCorner(into: &events)
            betweenLeft -= 1
        case .finished:
            break
        }
        return events
    }

    private func collapseEmptyPhases(into events: inout [EngineEvent]) {
        for _ in 0..<6 {
            switch phase {
            case .announce where announceLeft <= 0:
                beginLive(into: &events)
            case .rest where restLeft <= 0:
                beginAnnounce(round: roundIndex + 1)
            case .between where betweenLeft <= 0:
                beginNextBout(into: &events)
            default:
                return
            }
        }
    }

    private func beginAnnounce(round: Int) {
        roundIndex = round
        phase = .announce
        announceLeft = CombatClock.frames(seconds: config.announceDuration)
        introSent = false
        clearTransientCombat()
    }

    private func beginLive(into events: inout [EngineEvent]) {
        if !introSent {
            events.append(.announcement(.fightIntro(archetype, round: roundIndex)))
            introSent = true
        }
        phase = .live
        roundElapsed = 0
        roundBudget = max(1, CombatClock.frames(seconds: config.roundDuration))
        clapperFired = false
        roundDealt = 0
        roundTaken = 0
        idleFrames = CombatClock.frames(seconds: config.openingDelay)
        delayLeft = 0
        heldStep = nil
        attack = nil
        queue = []
        scheduledPunish = nil
        clearMotion()
        emitBell(into: &events)
        emitBreath(into: &events, force: true)
    }

    private func beginNextBout(into events: inout [EngineEvent]) {
        gauntletIndex += 1
        let order = FighterArchetype.gauntletOrder
        guard gauntletIndex < order.count else {
            phase = .finished
            return
        }
        archetype = order[gauntletIndex]
        if ownsDefaultBrain {
            brain = ArchetypeBrain(archetype: archetype)
        }
        resetBodies()
        roundScores = []
        totalDealt = 0
        totalTaken = 0
        outcome = nil
        beginAnnounce(round: 1)
        if announceLeft <= 0 {
            beginLive(into: &events)
        }
    }

    private func tickAnnounce(into events: inout [EngineEvent]) {
        if !introSent {
            events.append(.announcement(.fightIntro(archetype, round: roundIndex)))
            introSent = true
        }
        announceLeft -= 1
        emitBreath(into: &events, force: false)
    }

    private func tickLive(into events: inout [EngineEvent]) {
        roundElapsed += 1
        regenerate(fighting: true)
        emitBreath(into: &events, force: false)
        emitHeartbeat(into: &events)
        maybeClapper(into: &events)
        guard phase == .live else { return }

        if let punish = scheduledPunish, frame >= punish.frame {
            scheduledPunish = nil
            heldStep = nil
            delayLeft = 0
            queue.removeAll()
            beginStrike(punish.spec)
        }

        if attack != nil {
            tickAttack(into: &events)
        } else if delayLeft > 0 {
            delayLeft -= 1
            if delayLeft == 0, let step = heldStep {
                heldStep = nil
                beginStrike(step.strike)
                tickAttack(into: &events)
            }
        } else if idleFrames > 0 {
            idleFrames -= 1
        } else {
            pullPattern(into: &events)
        }

        guard phase == .live else { return }
        tickPlayerPunch(into: &events)
        guard phase == .live else { return }
        if roundElapsed >= roundBudget {
            endRound(into: &events)
        }
    }

    // MARK: - Opponent

    private func pullPattern(into events: inout [EngineEvent]) {
        var local = brain
        let ctx = BrainContext(
            playerGuarding: guarding,
            recentDucks: recentDuckCount(),
            distance: distance,
            opponentHurt: opponentHurt
        )
        let pattern = local.nextPattern(ctx: ctx, rng: &rng)
        brain = local
        guard let pattern else {
            idleFrames = 30
            return
        }
        if pattern.stepIn > 0 {
            let before = distance
            distance = max(archetype.minDistance, distance - pattern.stepIn)
            if distance < before - 0.0001 {
                emit(
                    .footworkScuff,
                    at: Vec3(x: archetype.stanceX, y: 0.02, z: distance),
                    intensity: 0.55,
                    pitch: 0.9,
                    into: &events
                )
            }
        }
        queue = pattern.steps
        gapAfter = pattern.gapAfterFrames
        beginQueuedStep(into: &events)
    }

    private func beginQueuedStep(into events: inout [EngineEvent]) {
        guard phase == .live else { return }
        guard !queue.isEmpty else {
            idleFrames = max(gapAfter, 1)
            return
        }
        let step = queue.removeFirst()
        if step.delayFrames > 0 {
            delayLeft = step.delayFrames
            heldStep = step
            return
        }
        beginStrike(step.strike)
        tickAttack(into: &events)
    }

    private func beginStrike(_ spec: StrikeSpec) {
        attack = LiveAttack(spec: spec, startFrame: frame, age: 0, resolved: false)
    }

    private func tickAttack(into events: inout [EngineEvent]) {
        guard var current = attack else { return }
        let spec = current.spec
        let age = current.age
        let tell = spec.tellFrames
        let wind = spec.windupFrames
        let total = spec.totalFrames

        if age >= total {
            attack = nil
            beginQueuedStep(into: &events)
            return
        }

        if age == 0 {
            emitTell(spec, into: &events)
        }
        if age == tell && wind > 0 && !spec.feint {
            emitWindup(spec, into: &events)
        }
        if age == tell + wind && !current.resolved {
            current.resolved = true
            attack = current
            if spec.feint {
                if scheduledPunish == nil {
                    record(
                        spec: spec,
                        attacker: .opponent,
                        outcome: .feintIgnored,
                        damage: 0,
                        into: &events
                    )
                }
            } else {
                resolveIncoming(spec, into: &events)
            }
            guard phase == .live, var still = attack else { return }
            still.resolved = true
            current = still
        }
        current.age = age + 1
        attack = current
    }

    private func resolveIncoming(_ spec: StrikeSpec, into events: inout [EngineEvent]) {
        let evasion = evasion(against: spec)
        switch evasion {
        case .slip:
            playerStamina = min(playerStaminaMax, playerStamina + CombatBalance.cleanSlipStaminaRefund)
            counterWindowUntil = frame + CombatBalance.counterWindowFrames
            emit(
                .cleanSlipWhiff,
                at: Vec3(x: spec.hand.sign * 0.14, y: CombatBalance.earHeight, z: 0.08),
                intensity: 0.45,
                pitch: 1.35,
                into: &events
            )
            events.append(.haptic(HapticCue(time: now, pattern: .cleanSlipTick, intensity: 0.55)))
            record(spec: spec, attacker: .opponent, outcome: .slipped, damage: 0, into: &events)
        case .duck:
            emit(
                .duckWhiff,
                at: Vec3(x: 0, y: 1.05, z: 0.12),
                intensity: 0.4,
                pitch: 0.75,
                into: &events
            )
            events.append(.haptic(HapticCue(time: now, pattern: .duck, intensity: 0.4)))
            record(spec: spec, attacker: .opponent, outcome: .ducked, damage: 0, into: &events)
        case .intoHook:
            let damage = spec.damage * CombatBalance.intoHookScale
            hurtPlayer(damage, spec: spec, staggerFrames: 36, outcome: .slippedIntoHook, into: &events)
        case .intoUppercut:
            let scale = duckIsSpam ? CombatBalance.duckSpamScale : 1
            hurtPlayer(spec.damage * scale, spec: spec, staggerFrames: 30, outcome: .duckedIntoUppercut, into: &events)
        case .blocked:
            applyBlock(spec, into: &events)
        case .hit:
            let outcome: HitOutcome = spec.punish ? .punishLanded : .landed
            hurtPlayer(spec.damage, spec: spec, staggerFrames: spec.punish ? 34 : 27, outcome: outcome, into: &events)
        }
    }

    private enum Evasion {
        case slip
        case duck
        case intoHook
        case intoUppercut
        case blocked
        case hit
    }

    private func evasion(against spec: StrikeSpec) -> Evasion {
        let balanced = frame > offBalanceUntil && frame > staggerUntil
        let slipping = balanced && slip != nil && frame >= slip!.start && frame < slip!.end
        let ducking = balanced && duck != nil && frame >= duck!.start && frame < duck!.end
        if slipping, let slip {
            switch spec.kind {
            case .jab, .cross:
                if slip.lane == spec.lane { return .slip }
            case .hook, .bodyHook:
                if slip.lane == spec.lane {
                    return guarding ? .blocked : .intoHook
                }
                return .slip
            case .uppercut:
                return .slip
            }
        }
        if ducking {
            switch spec.kind {
            case .hook, .bodyHook:
                return .duck
            case .uppercut:
                if guarding { return .blocked }
                return .intoUppercut
            case .jab, .cross:
                break
            }
        }
        if guarding && frame > staggerUntil {
            return .blocked
        }
        return .hit
    }

    private func applyBlock(_ spec: StrikeSpec, into events: inout [EngineEvent]) {
        if guardStamina + 0.0001 >= spec.guardDrain {
            guardStamina -= spec.guardDrain
            playerStamina -= spec.guardDrain * CombatBalance.blockStaminaScale
            let chip = spec.damage * CombatBalance.blockDamageScale
            playerHealth -= chip
            roundTaken += chip
            totalTaken += chip
            emit(
                .guardThud,
                at: earPosition(spec),
                intensity: 0.6,
                pitch: 0.7,
                into: &events
            )
            events.append(.haptic(HapticCue(time: now, pattern: .blockedThud, intensity: 0.55)))
            record(spec: spec, attacker: .opponent, outcome: .blocked, damage: chip, into: &events)
            if playerHealth <= 0 {
                playerHealth = 0
                knockout(winner: .opponent, into: &events)
            }
        } else {
            guardStamina = 0
            playerStamina = max(0, playerStamina - 20)
            guarding = false
            emit(
                .guardBreak,
                at: earPosition(spec),
                intensity: 0.9,
                pitch: 0.55,
                into: &events
            )
            hurtPlayer(spec.damage, spec: spec, staggerFrames: 34, outcome: .guardBroken, into: &events)
        }
    }

    private func hurtPlayer(
        _ damage: Double,
        spec: StrikeSpec,
        staggerFrames: Int,
        outcome: HitOutcome,
        into events: inout [EngineEvent]
    ) {
        playerHealth -= damage
        roundTaken += damage
        totalTaken += damage
        staggerUntil = frame + staggerFrames
        pendingPunch = nil
        counterWindowUntil = -1
        emit(
            .playerHitStagger,
            at: earPosition(spec),
            intensity: min(1, 0.45 + damage / 20),
            pitch: spec.target == .body ? 0.7 : 0.9,
            into: &events
        )
        events.append(.haptic(HapticCue(
            time: now,
            pattern: outcome == .guardBroken ? .guardBreak : .playerHitStagger,
            intensity: min(1, 0.5 + damage / 24)
        )))
        record(spec: spec, attacker: .opponent, outcome: outcome, damage: damage, into: &events)
        if playerHealth <= 0 {
            playerHealth = 0
            knockout(winner: .opponent, into: &events)
        }
    }

    // MARK: - Player

    private func trySlip(_ lane: Lane, into events: inout [EngineEvent]) {
        guard frame > offBalanceUntil else { return }
        guard frame > actionLockUntil else { return }
        if biteFeintIfNeeded(into: &events) {
            spend(CombatBalance.slipStaminaCost)
            actionLockUntil = frame + CombatBalance.slipLockFrames
            return
        }
        slip = ActiveWindow(lane: lane, start: frame + 1, end: frame + 1 + CombatBalance.slipFrames)
        spend(CombatBalance.slipStaminaCost)
        actionLockUntil = frame + CombatBalance.slipLockFrames
    }

    private func tryDuck(into events: inout [EngineEvent]) {
        guard frame > offBalanceUntil else { return }
        guard frame > actionLockUntil else { return }
        if biteFeintIfNeeded(into: &events) {
            spend(CombatBalance.duckStaminaCost)
            actionLockUntil = frame + CombatBalance.duckFrames
            return
        }
        duckIsSpam = lastDuckFrame >= 0 && (frame - lastDuckFrame) <= CombatBalance.duckSpamWindowFrames
        lastDuckFrame = frame
        duckHistory.append(frame)
        duck = ActiveWindow(lane: .left, start: frame + 1, end: frame + 1 + CombatBalance.duckFrames)
        spend(CombatBalance.duckStaminaCost)
        actionLockUntil = frame + CombatBalance.duckFrames
    }

    private func tryCounter(_ hand: Hand, into events: inout [EngineEvent]) {
        guard frame > offBalanceUntil else { return }
        guard pendingPunch == nil else { return }
        let windowed = frame < counterWindowUntil
        let cost = windowed ? CombatBalance.windowCounterStaminaCost : CombatBalance.coldCounterStaminaCost
        spend(cost)
        pendingPunch = PendingPunch(
            framesLeft: windowed ? CombatBalance.fastCounterFrames : CombatBalance.slowCounterFrames,
            damage: windowed ? CombatBalance.windowCounterDamage : CombatBalance.coldCounterDamage,
            hand: hand,
            windowed: windowed,
            probe: false
        )
    }

    private func tryProbe(into events: inout [EngineEvent]) {
        spend(CombatBalance.probeStaminaCost)
        if let attack, attack.spec.feint, !attack.resolved, attack.age < attack.spec.tellFrames {
            let spec = attack.spec
            clearAttackQueue()
            idleFrames = 28
            dealToOpponent(
                CombatBalance.probeDamage,
                hand: .left,
                kind: .jab,
                outcome: .feintChecked,
                windowed: false,
                probe: true,
                into: &events
            )
            record(
                spec: spec,
                attacker: .opponent,
                outcome: .feintChecked,
                damage: CombatBalance.probeDamage,
                into: &events
            )
            return
        }
        if let attack, attack.spec.interruptible, inWindup(attack) {
            clearAttackQueue()
            idleFrames = 22
            dealToOpponent(
                CombatBalance.probeInterruptDamage,
                hand: .left,
                kind: .jab,
                outcome: .interrupted,
                windowed: false,
                probe: true,
                into: &events
            )
            return
        }
        guard pendingPunch == nil else { return }
        pendingPunch = PendingPunch(
            framesLeft: CombatBalance.probeFrames,
            damage: CombatBalance.probeDamage,
            hand: .left,
            windowed: false,
            probe: true
        )
    }

    @discardableResult
    private func biteFeintIfNeeded(into events: inout [EngineEvent]) -> Bool {
        guard let attack, attack.spec.feint, !attack.resolved, attack.age < attack.spec.tellFrames else {
            return false
        }
        guard scheduledPunish == nil else { return true }
        offBalanceUntil = frame + CombatBalance.offBalanceFrames
        slip = nil
        duck = nil
        counterWindowUntil = -1
        let spec = attack.spec
        scheduledPunish = (
            frame: attack.startFrame + spec.tellFrames,
            spec: .punishHook(fromFeint: spec.hand)
        )
        queue.removeAll()
        heldStep = nil
        delayLeft = 0
        record(spec: spec, attacker: .opponent, outcome: .feintBaited, damage: 0, into: &events)
        emit(
            .footworkScuff,
            at: Vec3(x: spec.hand.sign * 0.2, y: 0.02, z: distance),
            intensity: 0.4,
            pitch: 1.1,
            into: &events
        )
        return true
    }

    private func tickPlayerPunch(into events: inout [EngineEvent]) {
        guard var punch = pendingPunch else { return }
        if frame <= staggerUntil || frame <= offBalanceUntil {
            pendingPunch = nil
            recordPlayer(
                hand: punch.hand,
                kind: punch.probe ? .jab : .cross,
                outcome: .counterWhiffed,
                damage: 0,
                into: &events
            )
            return
        }
        punch.framesLeft -= 1
        if punch.framesLeft > 0 {
            pendingPunch = punch
            return
        }
        pendingPunch = nil
        resolvePlayerPunch(punch, into: &events)
    }

    private func resolvePlayerPunch(_ punch: PendingPunch, into events: inout [EngineEvent]) {
        if let attack, !attack.spec.feint {
            let age = attack.age
            let tell = attack.spec.tellFrames
            let windEnd = tell + attack.spec.windupFrames
            if age >= tell && age < windEnd {
                if punch.windowed {
                    clearAttackQueue()
                    idleFrames = 20
                }
                landPlayer(punch, outcome: punch.probe ? .probeLanded : .counterLanded, into: &events)
                return
            }
            if age < tell && punch.windowed {
                clearAttackQueue()
                idleFrames = 18
                landPlayer(punch, outcome: .counterLanded, into: &events)
                return
            }
        }
        if punch.windowed {
            playerStamina = min(playerStaminaMax, playerStamina + CombatBalance.windowCounterStaminaBonus)
            let before = distance
            distance = min(archetype.startDistance, distance + CombatBalance.pushback)
            if distance > before + 0.0001 {
                emit(
                    .footworkScuff,
                    at: Vec3(x: archetype.stanceX, y: 0.02, z: distance),
                    intensity: 0.5,
                    pitch: 0.8,
                    into: &events
                )
            }
        }
        let outcome: HitOutcome = punch.probe ? .probeLanded : .counterLanded
        landPlayer(punch, outcome: outcome, into: &events)
    }

    private func landPlayer(_ punch: PendingPunch, outcome: HitOutcome, into events: inout [EngineEvent]) {
        dealToOpponent(
            punch.damage,
            hand: punch.hand,
            kind: punch.probe ? .jab : (punch.windowed ? .cross : .cross),
            outcome: outcome,
            windowed: punch.windowed,
            probe: punch.probe,
            into: &events
        )
    }

    private func dealToOpponent(
        _ damage: Double,
        hand: Hand,
        kind: StrikeKind,
        outcome: HitOutcome,
        windowed: Bool,
        probe: Bool,
        into events: inout [EngineEvent]
    ) {
        opponentHealth -= damage
        roundDealt += damage
        totalDealt += damage
        opponentStamina = max(0, opponentStamina - (windowed ? 14 : 6))
        let close = glovePosition(hand: hand, target: .head, close: true)
        if windowed && !probe {
            emit(
                .cleanCounterCrack,
                at: close,
                intensity: 0.95,
                pitch: 1.15,
                into: &events
            )
            events.append(.haptic(HapticCue(time: now, pattern: .cleanCounterCrack, intensity: 0.9)))
        } else if probe {
            emit(.probeSnap, at: close, intensity: 0.4, pitch: 1.4, into: &events)
            events.append(.haptic(HapticCue(time: now, pattern: .probeTap, intensity: 0.35)))
        } else {
            emit(.opponentHurt, at: close, intensity: 0.7, pitch: 1, into: &events)
            events.append(.haptic(HapticCue(time: now, pattern: .cleanCounterCrack, intensity: 0.55)))
        }
        recordPlayer(hand: hand, kind: kind, outcome: outcome, damage: damage, into: &events)
        if opponentHealth <= 0 {
            opponentHealth = 0
            knockout(winner: .player, into: &events)
        }
    }

    private func inWindup(_ attack: LiveAttack) -> Bool {
        let age = attack.age
        let tell = attack.spec.tellFrames
        return age >= tell && age < tell + attack.spec.windupFrames
    }

    private func clearAttackQueue() {
        attack = nil
        queue.removeAll()
        heldStep = nil
        delayLeft = 0
        scheduledPunish = nil
    }

    private func spend(_ amount: Double) {
        playerStamina = max(0, playerStamina - amount)
    }

    // MARK: - Round flow

    private func endRound(into events: inout [EngineEvent]) {
        emitBell(into: &events)
        let score = scoreRound()
        roundScores.append(score)
        roundDealt = 0
        roundTaken = 0
        clearTransientCombat()
        if roundIndex < config.rounds {
            phase = .rest
            restLeft = CombatClock.frames(seconds: config.restDuration)
            events.append(.announcement(.rest(afterRound: roundIndex)))
            playerStamina = min(playerStaminaMax, playerStamina + 18)
            guardStamina = min(guardStaminaMax, guardStamina + 28)
        } else {
            let decision = makeDecision()
            events.append(.announcement(.decision(
                winner: decision.winner,
                playerScore: playerPoints,
                opponentScore: opponentPoints
            )))
            closeBout(decision, into: &events)
        }
    }

    private func scoreRound() -> (Int, Int) {
        let diff = roundDealt - roundTaken
        if abs(diff) < 4 { return (10, 10) }
        if diff >= 16 { return (10, 8) }
        if diff > 0 { return (10, 9) }
        if -diff >= 16 { return (8, 10) }
        return (9, 10)
    }

    private var playerPoints: Int { roundScores.reduce(0) { $0 + $1.0 } }
    private var opponentPoints: Int { roundScores.reduce(0) { $0 + $1.1 } }

    private func makeDecision() -> BoutOutcome {
        let player = playerPoints
        let opponent = opponentPoints
        let winner: Corner?
        if player > opponent {
            winner = .player
        } else if opponent > player {
            winner = .opponent
        } else if totalDealt > totalTaken + 0.5 {
            winner = .player
        } else if totalTaken > totalDealt + 0.5 {
            winner = .opponent
        } else {
            winner = nil
        }
        return .decision(winner: winner, playerScore: player, opponentScore: opponent)
    }

    private func knockout(winner: Corner, into events: inout [EngineEvent]) {
        guard phase != .finished else { return }
        emitBell(into: &events)
        events.append(.announcement(.knockout(winner: winner)))
        closeBout(.knockout(winner: winner), into: &events)
    }

    private func closeBout(_ result: BoutOutcome, into events: inout [EngineEvent]) {
        guard phase != .finished else { return }
        results.append(BoutResult(fighter: archetype, outcome: result))
        outcome = result
        clearTransientCombat()
        let playerStopped: Bool
        if case .knockout(let winner) = result, winner == .opponent {
            playerStopped = true
        } else {
            playerStopped = false
        }
        let more = mode.isGauntlet && gauntletIndex + 1 < FighterArchetype.gauntletOrder.count
        if more && !playerStopped {
            phase = .between
            betweenLeft = CombatClock.frames(seconds: config.betweenBoutDuration)
            introSent = false
        } else {
            phase = .finished
        }
    }

    private func resetBodies() {
        playerHealth = config.playerHealth
        opponentHealth = config.opponentHealth
        playerStamina = config.playerStamina
        guardStamina = config.guardStamina
        opponentStamina = 100
        distance = archetype.startDistance
    }

    private func clearTransientCombat() {
        attack = nil
        queue = []
        heldStep = nil
        delayLeft = 0
        scheduledPunish = nil
        pendingPunch = nil
        clearMotion()
    }

    private func clearMotion() {
        guarding = false
        slip = nil
        duck = nil
        duckIsSpam = false
        lastDuckFrame = -1_000
        duckHistory = []
        offBalanceUntil = -1
        staggerUntil = -1
        counterWindowUntil = -1
        actionLockUntil = -1
    }

    private func tickCorner(into events: inout [EngineEvent]) {
        let boost = 2.2
        playerStamina = min(playerStaminaMax, playerStamina + config.staminaRegen / Double(CombatClock.hz) * boost)
        guardStamina = min(guardStaminaMax, guardStamina + config.guardRegen / Double(CombatClock.hz) * boost)
        emitBreath(into: &events, force: false)
    }

    private func regenerate(fighting: Bool) {
        guard fighting else { return }
        let per = 1 / Double(CombatClock.hz)
        if guarding {
            playerStamina -= CombatBalance.guardHoldPerSecond * per
        } else {
            playerStamina += config.staminaRegen * per
            guardStamina += config.guardRegen * per
        }
        if attack == nil {
            opponentStamina = min(100, opponentStamina + 0.04)
        } else {
            opponentStamina = max(0, opponentStamina - 0.03)
        }
        clampPools()
    }

    private func clampPools() {
        playerHealth = min(playerHealthMax, max(0, playerHealth))
        opponentHealth = min(opponentHealthMax, max(0, opponentHealth))
        playerStamina = min(playerStaminaMax, max(0, playerStamina))
        guardStamina = min(guardStaminaMax, max(0, guardStamina))
    }

    // MARK: - Cues

    private var now: Double { CombatClock.seconds(frames: frame) }

    private func maybeClapper(into events: inout [EngineEvent]) {
        let ten = CombatClock.frames(seconds: 10)
        guard !clapperFired, roundBudget > ten else { return }
        if roundBudget - roundElapsed <= ten {
            clapperFired = true
            emit(
                .tenSecondClapper,
                at: Vec3(x: 0.2, y: 2.1, z: 0.6),
                intensity: 0.7,
                pitch: 1,
                into: &events
            )
            events.append(.haptic(HapticCue(time: now, pattern: .clapper, intensity: 0.45)))
        }
    }

    private func emitHeartbeat(into events: inout [EngineEvent]) {
        let critical = playerStamina <= CombatBalance.lowStamina || playerHealth <= CombatBalance.lowHealth
        guard critical else {
            heartbeatCooldown = 0
            return
        }
        if heartbeatCooldown <= 0 {
            let healthCritical = playerHealth <= CombatBalance.lowHealth
            emit(
                .lowStaminaHeartbeat,
                at: Vec3(x: 0, y: 1.2, z: 0.05),
                intensity: healthCritical ? 0.85 : 0.6,
                cadence: healthCritical ? 1.7 : 1.15,
                pitch: healthCritical ? 1.2 : 0.9,
                into: &events
            )
            events.append(.haptic(HapticCue(
                time: now,
                pattern: .lowStaminaHeartbeat,
                intensity: healthCritical ? 0.8 : 0.55
            )))
            heartbeatCooldown = CombatBalance.heartbeatEvery
        } else {
            heartbeatCooldown -= 1
        }
    }

    private func emitBreath(into events: inout [EngineEvent], force: Bool) {
        if !force {
            if breathCooldown > 0 {
                breathCooldown -= 1
                return
            }
        }
        breathCooldown = CombatBalance.breathEvery
        let fatigue = 1 - (opponentStamina / 100)
        let cadence = 0.32 + opponentHurt * 0.38 + fatigue * 0.16
        let pitch = 0.92 + opponentHurt * 0.28
        let intensity = 0.28 + fatigue * 0.35 + opponentHurt * 0.2
        emit(
            .breathing,
            at: headPosition,
            intensity: min(1, intensity),
            cadence: cadence,
            pitch: pitch,
            into: &events
        )
    }

    private func emitTell(_ spec: StrikeSpec, into events: inout [EngineEvent]) {
        let glove = glovePosition(hand: spec.hand, target: spec.target, close: false)
        emit(
            .footworkScuff,
            at: Vec3(x: glove.x * 0.65, y: 0.02, z: distance),
            intensity: spec.feint ? 0.35 : 0.5,
            pitch: spec.feint ? 1.15 : 0.95,
            into: &events
        )
        if spec.feint {
            emit(
                .feintInhale,
                at: Vec3(x: glove.x, y: 1.5, z: distance),
                intensity: 0.55,
                cadence: 0.9,
                pitch: 1.2,
                into: &events
            )
        } else {
            emit(
                .weightShift,
                at: glove,
                intensity: 0.5,
                pitch: spec.kind == .jab ? 1.05 : 0.9,
                into: &events
            )
        }
    }

    private func emitWindup(_ spec: StrikeSpec, into events: inout [EngineEvent]) {
        let from = glovePosition(hand: spec.hand, target: spec.target, close: false)
        let to = glovePosition(hand: spec.hand, target: spec.target, close: true)
        let travel = CombatClock.seconds(frames: spec.windupFrames + spec.impactFrames)
        let power = spec.kind == .jab ? 1.22 : 0.84
        emit(
            .punchWindup,
            at: from,
            intensity: 0.45,
            pitch: power,
            into: &events
        )
        emit(
            .punchExhale,
            at: Vec3(x: from.x * 0.4, y: 1.48, z: distance * 0.85),
            intensity: spec.kind == .jab ? 0.4 : 0.62,
            pitch: power,
            into: &events
        )
        var whoosh = SpatialAudioCue(
            time: now,
            position: from,
            travelTo: to,
            travelDuration: travel,
            intensity: min(1, 0.5 + spec.damage / 20),
            cadence: 0,
            pitch: power,
            kind: .gloveWhoosh
        )
        whoosh.travelDuration = max(travel, CombatClock.step)
        events.append(.audio(whoosh))
    }

    private func emitBell(into events: inout [EngineEvent]) {
        emit(
            .bell,
            at: Vec3(x: 0, y: 2.25, z: 0.8),
            intensity: 0.8,
            pitch: 1,
            into: &events
        )
        events.append(.haptic(HapticCue(time: now, pattern: .bell, intensity: 0.4)))
    }

    private func emit(
        _ kind: AudioCueKind,
        at position: Vec3,
        intensity: Double,
        cadence: Double = 0,
        pitch: Double,
        into events: inout [EngineEvent]
    ) {
        events.append(.audio(SpatialAudioCue(
            time: now,
            position: position,
            intensity: intensity,
            cadence: cadence,
            pitch: pitch,
            kind: kind
        )))
    }

    private func glovePosition(hand: Hand, target: StrikeTarget, close: Bool) -> Vec3 {
        let x = archetype.stanceX + hand.sign * CombatBalance.handReach * (close ? 0.45 : 1)
        let y: Double
        switch target {
        case .body:
            y = close ? 1.0 : 1.05
        case .head:
            y = close ? 1.36 : 1.52
        }
        let z = close ? 0.22 : distance
        return Vec3(x: x, y: y, z: z)
    }

    private func earPosition(_ spec: StrikeSpec) -> Vec3 {
        if spec.kind == .uppercut {
            return Vec3(x: spec.hand.sign * 0.08, y: 1.28, z: 0.16)
        }
        let y = spec.target == .body ? 1.0 : 1.36
        return Vec3(x: spec.hand.sign * 0.16, y: y, z: 0.18)
    }

    private func phase(of attack: LiveAttack) -> AttackPhase {
        let age = attack.age
        let tell = attack.spec.tellFrames
        let wind = attack.spec.windupFrames
        let impact = attack.spec.impactFrames
        if age < tell { return .tell }
        if age < tell + wind { return .windup }
        if age < tell + wind + max(impact, 1) && !attack.spec.feint { return .impact }
        return .recovery
    }

    private func record(
        spec: StrikeSpec,
        attacker: Attacker,
        outcome: HitOutcome,
        damage: Double,
        into events: inout [EngineEvent]
    ) {
        let resolution = StrikeResolution(
            time: now,
            attacker: attacker,
            kind: spec.kind,
            hand: spec.hand,
            lane: spec.lane,
            feint: spec.feint,
            punish: spec.punish,
            outcome: outcome,
            damage: damage,
            positionX: glovePosition(hand: spec.hand, target: spec.target, close: true).x
        )
        log.append(resolution)
        events.append(.resolution(resolution))
    }

    private func recordPlayer(
        hand: Hand,
        kind: StrikeKind,
        outcome: HitOutcome,
        damage: Double,
        into events: inout [EngineEvent]
    ) {
        let resolution = StrikeResolution(
            time: now,
            attacker: .player,
            kind: kind,
            hand: hand,
            lane: hand.lane,
            feint: false,
            punish: false,
            outcome: outcome,
            damage: damage,
            positionX: glovePosition(hand: hand, target: .head, close: true).x
        )
        log.append(resolution)
        events.append(.resolution(resolution))
    }

    private func recentDuckCount() -> Int {
        duckHistory.filter { frame - $0 <= 60 }.count
    }
}

extension BoutMode {
    var openingFighter: FighterArchetype {
        switch self {
        case .fighter(let fighter):
            return fighter
        case .gauntlet:
            return .jabber
        }
    }

    var isGauntlet: Bool {
        if case .gauntlet = self { return true }
        return false
    }
}
