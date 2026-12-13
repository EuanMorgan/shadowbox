/// Frame counts are on the 60 Hz combat clock. Durations are multiples of one frame
/// so tests and the device agree on when a whoosh becomes a legal slip.
public enum CombatBalance {
    public static let slipFrames = 16
    public static let duckFrames = 16
    public static let counterWindowFrames = 24
    public static let fastCounterFrames = 4
    public static let slowCounterFrames = 14
    public static let probeFrames = 3
    public static let offBalanceFrames = 50
    public static let duckSpamWindowFrames = 90
    public static let slipLockFrames = 16
    public static let slipStaminaCost = 4.0
    public static let duckStaminaCost = 5.0
    public static let probeStaminaCost = 7.0
    public static let coldCounterStaminaCost = 10.0
    public static let windowCounterStaminaCost = 4.0
    public static let cleanSlipStaminaRefund = 12.0
    public static let windowCounterStaminaBonus = 6.0
    public static let blockDamageScale = 0.28
    public static let blockStaminaScale = 0.35
    public static let intoHookScale = 1.25
    public static let duckSpamScale = 1.5
    public static let windowCounterDamage = 16.0
    public static let coldCounterDamage = 8.0
    public static let probeDamage = 3.0
    public static let probeInterruptDamage = 4.0
    public static let lowStamina = 28.0
    public static let lowHealth = 30.0
    public static let heartbeatEvery = 60
    public static let breathEvery = 36
    public static let guardHoldPerSecond = 6.0
    public static let pushback = 0.125
    public static let handReach = 0.375
    public static let earHeight = 1.45
    public static let interruptWindupFrames = 9
}

public struct StrikeSpec: Equatable, Sendable {
    public var kind: StrikeKind
    public var hand: Hand
    public var target: StrikeTarget
    public var feint: Bool
    public var punish: Bool
    public var tellFrames: Int
    public var windupFrames: Int
    public var impactFrames: Int
    public var recoveryFrames: Int
    public var damage: Double
    public var guardDrain: Double

    public init(
        kind: StrikeKind,
        hand: Hand,
        target: StrikeTarget,
        feint: Bool = false,
        punish: Bool = false,
        tellFrames: Int,
        windupFrames: Int,
        impactFrames: Int,
        recoveryFrames: Int,
        damage: Double,
        guardDrain: Double
    ) {
        self.kind = kind
        self.hand = hand
        self.target = target
        self.feint = feint
        self.punish = punish
        self.tellFrames = tellFrames
        self.windupFrames = windupFrames
        self.impactFrames = impactFrames
        self.recoveryFrames = recoveryFrames
        self.damage = damage
        self.guardDrain = guardDrain
    }

    public var lane: Lane { hand.lane }

    public var totalFrames: Int {
        tellFrames + windupFrames + impactFrames + recoveryFrames
    }

    /// Slow committed shots can be stabbed out by a probe. Jabs and short flurries cannot.
    public var interruptible: Bool {
        !feint && kind != .jab && windupFrames >= CombatBalance.interruptWindupFrames
    }

    public static let jabberJab = StrikeSpec(
        kind: .jab, hand: .left, target: .head,
        tellFrames: 18, windupFrames: 12, impactFrames: 6, recoveryFrames: 16,
        damage: 7, guardDrain: 16
    )

    public static let jabberCross = StrikeSpec(
        kind: .cross, hand: .right, target: .head,
        tellFrames: 18, windupFrames: 12, impactFrames: 6, recoveryFrames: 18,
        damage: 12, guardDrain: 26
    )

    public static let jabberHook = StrikeSpec(
        kind: .hook, hand: .left, target: .head,
        tellFrames: 18, windupFrames: 12, impactFrames: 6, recoveryFrames: 18,
        damage: 11, guardDrain: 24
    )

    public static let uppercut = StrikeSpec(
        kind: .uppercut, hand: .left, target: .head,
        tellFrames: 12, windupFrames: 10, impactFrames: 5, recoveryFrames: 14,
        damage: 10, guardDrain: 20
    )

    public static let ghostJab = StrikeSpec(
        kind: .jab, hand: .right, target: .head,
        tellFrames: 20, windupFrames: 12, impactFrames: 6, recoveryFrames: 16,
        damage: 7, guardDrain: 16
    )

    public static let ghostCross = StrikeSpec(
        kind: .cross, hand: .left, target: .head,
        tellFrames: 20, windupFrames: 12, impactFrames: 6, recoveryFrames: 18,
        damage: 13, guardDrain: 28
    )

    public static func ghostFeint(hand: Hand) -> StrikeSpec {
        StrikeSpec(
            kind: hand == .right ? .jab : .cross,
            hand: hand,
            target: .head,
            feint: true,
            tellFrames: 24, windupFrames: 0, impactFrames: 0, recoveryFrames: 12,
            damage: 0, guardDrain: 0
        )
    }

    public static func swarmerBody(hand: Hand, tellFrames: Int) -> StrikeSpec {
        StrikeSpec(
            kind: .bodyHook, hand: hand, target: .body,
            tellFrames: tellFrames, windupFrames: 8, impactFrames: 5, recoveryFrames: 10,
            damage: 8, guardDrain: 30
        )
    }

    public static func swarmerHead(hand: Hand, tellFrames: Int, straight: Bool) -> StrikeSpec {
        let kind: StrikeKind = straight ? (hand == .left ? .jab : .cross) : .hook
        return StrikeSpec(
            kind: kind, hand: hand, target: .head,
            tellFrames: tellFrames, windupFrames: 8, impactFrames: 5, recoveryFrames: 10,
            damage: 8, guardDrain: straight ? 18 : 22
        )
    }

    public static func punishHook(fromFeint hand: Hand) -> StrikeSpec {
        let other = hand.other
        return StrikeSpec(
            kind: .hook, hand: other, target: .head, punish: true,
            tellFrames: 6, windupFrames: 8, impactFrames: 5, recoveryFrames: 14,
            damage: 14, guardDrain: 22
        )
    }
}

public struct PatternStep: Equatable, Sendable {
    public var delayFrames: Int
    public var strike: StrikeSpec

    public init(delayFrames: Int, strike: StrikeSpec) {
        self.delayFrames = delayFrames
        self.strike = strike
    }
}

public struct AttackPattern: Equatable, Sendable {
    public var steps: [PatternStep]
    public var gapAfterFrames: Int
    /// Metres the opponent steps toward the player as the pattern starts.
    public var stepIn: Double

    public init(steps: [PatternStep], gapAfterFrames: Int, stepIn: Double) {
        self.steps = steps
        self.gapAfterFrames = gapAfterFrames
        self.stepIn = stepIn
    }
}

public struct BrainContext: Equatable, Sendable {
    public var playerGuarding: Bool
    public var recentDucks: Int
    public var distance: Double
    public var opponentHurt: Double

    public init(playerGuarding: Bool, recentDucks: Int, distance: Double, opponentHurt: Double) {
        self.playerGuarding = playerGuarding
        self.recentDucks = recentDucks
        self.distance = distance
        self.opponentHurt = opponentHurt
    }
}

public protocol OpponentBrain {
    mutating func nextPattern(ctx: BrainContext, rng: inout SeededRNG) -> AttackPattern?
}
