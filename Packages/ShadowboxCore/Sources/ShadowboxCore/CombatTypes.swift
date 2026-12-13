public enum FighterArchetype: String, Equatable, Hashable, Sendable, CaseIterable {
    case jabber
    case swarmer
    case ghost

    public static let gauntletOrder: [FighterArchetype] = [.jabber, .swarmer, .ghost]

    public var displayName: String {
        switch self {
        case .jabber: return "The Jabber"
        case .swarmer: return "The Swarmer"
        case .ghost: return "The Ghost"
        }
    }

    public var epithet: String {
        switch self {
        case .jabber: return "Orthodox technician"
        case .swarmer: return "Pressure fighter"
        case .ghost: return "Southpaw counter"
        }
    }

    public var blurb: String {
        switch self {
        case .jabber: return "Left jab, right cross. Slip when you hear the whoosh."
        case .swarmer: return "Steps in and throws in bunches. A high guard will break."
        case .ghost: return "Right-hand lead. An inhale with no whoosh is a feint."
        }
    }

    public var stance: Stance {
        self == .ghost ? .southpaw : .orthodox
    }

    public var startDistance: Double {
        switch self {
        case .jabber: return 1.25
        case .swarmer: return 1.5
        case .ghost: return 1.25
        }
    }

    public var minDistance: Double {
        switch self {
        case .jabber: return 1
        case .swarmer: return 0.5
        case .ghost: return 1.125
        }
    }

    /// Lateral bias of the stance, metres. Southpaw lives on the player's right.
    var stanceX: Double {
        switch self {
        case .jabber: return -0.0625
        case .swarmer: return 0
        case .ghost: return 0.125
        }
    }
}

public enum Stance: String, Equatable, Sendable {
    case orthodox
    case southpaw
}

public enum BoutMode: Equatable, Sendable {
    case fighter(FighterArchetype)
    case gauntlet
}

public enum Corner: String, Equatable, Sendable {
    case player
    case opponent
}

public enum Hand: String, Equatable, Sendable {
    case left
    case right

    public var lane: Lane {
        self == .left ? .left : .right
    }

    public var other: Hand {
        self == .left ? .right : .left
    }

    /// -1 left, +1 right.
    public var sign: Double {
        self == .left ? -1 : 1
    }
}

public enum Lane: String, Equatable, Sendable {
    case left
    case right
}

public enum StrikeTarget: String, Equatable, Sendable {
    case head
    case body
}

public enum StrikeKind: String, Equatable, Sendable {
    case jab
    case cross
    case hook
    case bodyHook
    case uppercut
}

public enum PlayerAction: String, Equatable, Sendable {
    case slipLeft
    case slipRight
    case duck
    case guardStart
    case guardEnd
    case counterLeft
    case counterRight
    case probeJab
}

public enum AttackPhase: String, Equatable, Sendable {
    case tell
    case windup
    case impact
    case recovery
}

public struct Telegraph: Equatable, Sendable {
    public var kind: StrikeKind
    public var hand: Hand
    public var lane: Lane
    public var target: StrikeTarget
    public var feint: Bool
    public var punish: Bool
    public var phase: AttackPhase

    public init(
        kind: StrikeKind,
        hand: Hand,
        lane: Lane,
        target: StrikeTarget,
        feint: Bool,
        punish: Bool,
        phase: AttackPhase
    ) {
        self.kind = kind
        self.hand = hand
        self.lane = lane
        self.target = target
        self.feint = feint
        self.punish = punish
        self.phase = phase
    }
}

public enum HitOutcome: String, Equatable, Sendable {
    case landed
    case blocked
    case guardBroken
    case slipped
    case ducked
    case slippedIntoHook
    case duckedIntoUppercut
    case interrupted
    case feintBaited
    case feintChecked
    case feintIgnored
    case punishLanded
    case counterLanded
    case counterWhiffed
    case probeLanded
}

public enum Attacker: String, Equatable, Sendable {
    case player
    case opponent
}

public struct StrikeResolution: Equatable, Sendable {
    public var time: Double
    public var attacker: Attacker
    public var kind: StrikeKind
    public var hand: Hand
    public var lane: Lane
    public var feint: Bool
    public var punish: Bool
    public var outcome: HitOutcome
    public var damage: Double
    public var positionX: Double

    public init(
        time: Double,
        attacker: Attacker,
        kind: StrikeKind,
        hand: Hand,
        lane: Lane,
        feint: Bool,
        punish: Bool,
        outcome: HitOutcome,
        damage: Double,
        positionX: Double
    ) {
        self.time = time
        self.attacker = attacker
        self.kind = kind
        self.hand = hand
        self.lane = lane
        self.feint = feint
        self.punish = punish
        self.outcome = outcome
        self.damage = damage
        self.positionX = positionX
    }
}

public enum BoutOutcome: Equatable, Sendable {
    case knockout(winner: Corner)
    case decision(winner: Corner?, playerScore: Int, opponentScore: Int)

    public var winner: Corner? {
        switch self {
        case .knockout(let winner):
            return winner
        case .decision(let winner, _, _):
            return winner
        }
    }
}

public struct BoutResult: Equatable, Sendable {
    public var fighter: FighterArchetype
    public var outcome: BoutOutcome

    public init(fighter: FighterArchetype, outcome: BoutOutcome) {
        self.fighter = fighter
        self.outcome = outcome
    }
}

public enum BoutPhase: Equatable, Sendable {
    case announce(round: Int, fighter: FighterArchetype)
    case live(round: Int, fighter: FighterArchetype)
    case rest(afterRound: Int, fighter: FighterArchetype)
    case betweenBouts(next: FighterArchetype)
    case finished(BoutOutcome)
}

public struct CombatSnapshot: Equatable, Sendable {
    public var phase: BoutPhase
    public var fighter: FighterArchetype
    public var round: Int
    public var rounds: Int
    public var timeRemaining: Double
    public var playerHealth: Double
    public var playerStamina: Double
    public var guardStamina: Double
    public var opponentHealth: Double
    public var opponentStamina: Double
    public var opponentHurt: Double
    public var opponentPosition: Vec3
    public var isGuarding: Bool
    public var counterWindow: Double
    public var isOffBalance: Bool
    public var distance: Double
    public var outcome: BoutOutcome?

    public init(
        phase: BoutPhase,
        fighter: FighterArchetype,
        round: Int,
        rounds: Int,
        timeRemaining: Double,
        playerHealth: Double,
        playerStamina: Double,
        guardStamina: Double,
        opponentHealth: Double,
        opponentStamina: Double,
        opponentHurt: Double,
        opponentPosition: Vec3,
        isGuarding: Bool,
        counterWindow: Double,
        isOffBalance: Bool,
        distance: Double,
        outcome: BoutOutcome?
    ) {
        self.phase = phase
        self.fighter = fighter
        self.round = round
        self.rounds = rounds
        self.timeRemaining = timeRemaining
        self.playerHealth = playerHealth
        self.playerStamina = playerStamina
        self.guardStamina = guardStamina
        self.opponentHealth = opponentHealth
        self.opponentStamina = opponentStamina
        self.opponentHurt = opponentHurt
        self.opponentPosition = opponentPosition
        self.isGuarding = isGuarding
        self.counterWindow = counterWindow
        self.isOffBalance = isOffBalance
        self.distance = distance
        self.outcome = outcome
    }
}

public struct BoutConfig: Equatable, Sendable {
    public var roundDuration: Double
    public var restDuration: Double
    public var announceDuration: Double
    public var betweenBoutDuration: Double
    public var rounds: Int
    public var playerHealth: Double
    public var opponentHealth: Double
    public var playerStamina: Double
    public var guardStamina: Double
    public var staminaRegen: Double
    public var guardRegen: Double
    /// Quiet beats after the bell before the first tell.
    public var openingDelay: Double

    public init(
        roundDuration: Double = 60,
        restDuration: Double = 8,
        announceDuration: Double = 2.5,
        betweenBoutDuration: Double = 8,
        rounds: Int = 3,
        playerHealth: Double = 100,
        opponentHealth: Double = 100,
        playerStamina: Double = 100,
        guardStamina: Double = 100,
        staminaRegen: Double = 10,
        guardRegen: Double = 22,
        openingDelay: Double = 0.55
    ) {
        self.roundDuration = roundDuration
        self.restDuration = restDuration
        self.announceDuration = announceDuration
        self.betweenBoutDuration = betweenBoutDuration
        self.rounds = rounds
        self.playerHealth = playerHealth
        self.opponentHealth = opponentHealth
        self.playerStamina = playerStamina
        self.guardStamina = guardStamina
        self.staminaRegen = staminaRegen
        self.guardRegen = guardRegen
        self.openingDelay = openingDelay
    }
}

public enum CombatClock {
    public static let hz = 60
    public static let step = 1.0 / 60.0

    public static func frames(seconds: Double) -> Int {
        Int((seconds * Double(hz)).rounded())
    }

    public static func seconds(frames: Int) -> Double {
        Double(frames) * step
    }
}
