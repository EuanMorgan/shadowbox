public struct ScriptedBrain: OpponentBrain {
    public var patterns: [AttackPattern]
    public var loop: Bool
    private var index = 0

    public init(patterns: [AttackPattern], loop: Bool = false) {
        self.patterns = patterns
        self.loop = loop
    }

    public mutating func nextPattern(ctx: BrainContext, rng: inout SeededRNG) -> AttackPattern? {
        guard !patterns.isEmpty else { return nil }
        if index >= patterns.count {
            guard loop else { return nil }
            index = 0
        }
        let pattern = patterns[index]
        index += 1
        return pattern
    }
}

public struct ArchetypeBrain: OpponentBrain {
    public var archetype: FighterArchetype

    public init(archetype: FighterArchetype) {
        self.archetype = archetype
    }

    public mutating func nextPattern(ctx: BrainContext, rng: inout SeededRNG) -> AttackPattern? {
        switch archetype {
        case .jabber:
            return jabber(rng: &rng)
        case .swarmer:
            return swarmer(ctx: ctx, rng: &rng)
        case .ghost:
            return ghost(rng: &rng)
        }
    }

    private mutating func jabber(rng: inout SeededRNG) -> AttackPattern {
        let gap = 48 + rng.int(below: 24)
        let roll = rng.int(below: 10)
        let steps: [PatternStep]
        switch roll {
        case 0...3:
            steps = [
                PatternStep(delayFrames: 0, strike: .jabberJab),
                PatternStep(delayFrames: 8, strike: .jabberCross)
            ]
        case 4...5:
            steps = [
                PatternStep(delayFrames: 0, strike: .jabberJab),
                PatternStep(delayFrames: 6, strike: .jabberJab),
                PatternStep(delayFrames: 8, strike: .jabberCross)
            ]
        case 6...7:
            steps = [
                PatternStep(delayFrames: 0, strike: .jabberJab),
                PatternStep(delayFrames: 8, strike: .jabberHook)
            ]
        case 8:
            steps = [PatternStep(delayFrames: 0, strike: .jabberJab)]
        default:
            steps = [
                PatternStep(delayFrames: 0, strike: .jabberJab),
                PatternStep(delayFrames: 8, strike: .jabberCross),
                PatternStep(delayFrames: 10, strike: .jabberHook)
            ]
        }
        return AttackPattern(steps: steps, gapAfterFrames: gap, stepIn: 0)
    }

    private mutating func swarmer(ctx: BrainContext, rng: inout SeededRNG) -> AttackPattern {
        if ctx.playerGuarding {
            return AttackPattern(
                steps: [
                    PatternStep(delayFrames: 0, strike: .swarmerBody(hand: .left, tellFrames: 14)),
                    PatternStep(delayFrames: 4, strike: .swarmerBody(hand: .right, tellFrames: 10)),
                    PatternStep(delayFrames: 4, strike: .swarmerBody(hand: .left, tellFrames: 10)),
                    PatternStep(delayFrames: 4, strike: .swarmerHead(hand: .right, tellFrames: 10, straight: false))
                ],
                gapAfterFrames: 16,
                stepIn: 0.125
            )
        }
        if ctx.recentDucks >= 2 {
            return AttackPattern(
                steps: [
                    PatternStep(delayFrames: 0, strike: .uppercut),
                    PatternStep(delayFrames: 6, strike: .swarmerHead(hand: .right, tellFrames: 10, straight: false))
                ],
                gapAfterFrames: 22,
                stepIn: 0.125
            )
        }
        let roll = rng.int(below: 3)
        let steps: [PatternStep]
        switch roll {
        case 0:
            steps = [
                PatternStep(delayFrames: 0, strike: .swarmerHead(hand: .left, tellFrames: 14, straight: true)),
                PatternStep(delayFrames: 4, strike: .swarmerHead(hand: .right, tellFrames: 10, straight: false)),
                PatternStep(delayFrames: 4, strike: .swarmerBody(hand: .left, tellFrames: 10)),
                PatternStep(delayFrames: 4, strike: .swarmerHead(hand: .right, tellFrames: 10, straight: false))
            ]
        case 1:
            steps = [
                PatternStep(delayFrames: 0, strike: .swarmerBody(hand: .left, tellFrames: 14)),
                PatternStep(delayFrames: 4, strike: .swarmerHead(hand: .right, tellFrames: 10, straight: true)),
                PatternStep(delayFrames: 4, strike: .swarmerBody(hand: .left, tellFrames: 10)),
                PatternStep(delayFrames: 4, strike: .swarmerHead(hand: .right, tellFrames: 10, straight: false))
            ]
        default:
            steps = [
                PatternStep(delayFrames: 0, strike: .swarmerHead(hand: .left, tellFrames: 14, straight: false)),
                PatternStep(delayFrames: 4, strike: .swarmerHead(hand: .right, tellFrames: 10, straight: true)),
                PatternStep(delayFrames: 4, strike: .swarmerBody(hand: .left, tellFrames: 10)),
                PatternStep(delayFrames: 4, strike: .swarmerBody(hand: .right, tellFrames: 10))
            ]
        }
        return AttackPattern(steps: steps, gapAfterFrames: 18 + rng.int(below: 10), stepIn: 0.125)
    }

    private mutating func ghost(rng: inout SeededRNG) -> AttackPattern {
        let gap = 36 + rng.int(below: 18)
        let roll = rng.int(below: 10)
        switch roll {
        case 0...3:
            return AttackPattern(
                steps: [
                    PatternStep(delayFrames: 0, strike: .ghostFeint(hand: .right)),
                    PatternStep(delayFrames: 14, strike: .ghostJab)
                ],
                gapAfterFrames: gap,
                stepIn: 0
            )
        case 4...6:
            return AttackPattern(
                steps: [
                    PatternStep(delayFrames: 0, strike: .ghostFeint(hand: .left)),
                    PatternStep(delayFrames: 14, strike: .ghostCross)
                ],
                gapAfterFrames: gap,
                stepIn: 0
            )
        case 7...8:
            return AttackPattern(
                steps: [
                    PatternStep(delayFrames: 0, strike: .ghostJab),
                    PatternStep(delayFrames: 8, strike: .ghostCross)
                ],
                gapAfterFrames: gap,
                stepIn: 0
            )
        default:
            return AttackPattern(
                steps: [PatternStep(delayFrames: 0, strike: .ghostFeint(hand: .right))],
                gapAfterFrames: gap,
                stepIn: 0
            )
        }
    }
}
