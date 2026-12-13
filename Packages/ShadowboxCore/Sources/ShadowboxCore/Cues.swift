public enum AudioCueKind: String, Equatable, Sendable, CaseIterable {
    case breathing
    case footworkScuff
    case weightShift
    case feintInhale
    case punchWindup
    case punchExhale
    case gloveWhoosh
    case cleanSlipWhiff
    case duckWhiff
    case guardThud
    case guardBreak
    case cleanCounterCrack
    case probeSnap
    case playerHitStagger
    case opponentHurt
    case lowStaminaHeartbeat
    case bell
    case tenSecondClapper
}

public struct SpatialAudioCue: Equatable, Sendable {
    public var time: Double
    public var position: Vec3
    /// Where a travelling cue (the whoosh) should arrive. Nil stays put.
    public var travelTo: Vec3?
    public var travelDuration: Double
    public var intensity: Double
    /// Breaths per second, or 0 when the cue has no rate.
    public var cadence: Double
    public var pitch: Double
    public var kind: AudioCueKind

    public init(
        time: Double,
        position: Vec3,
        travelTo: Vec3? = nil,
        travelDuration: Double = 0,
        intensity: Double,
        cadence: Double = 0,
        pitch: Double = 1,
        kind: AudioCueKind
    ) {
        self.time = time
        self.position = position
        self.travelTo = travelTo
        self.travelDuration = travelDuration
        self.intensity = intensity
        self.cadence = cadence
        self.pitch = pitch
        self.kind = kind
    }
}

public enum HapticPattern: String, Equatable, Sendable, CaseIterable {
    case cleanSlipTick
    case blockedThud
    case cleanCounterCrack
    case playerHitStagger
    case lowStaminaHeartbeat
    case guardBreak
    case duck
    case probeTap
    case bell
    case clapper
}

public struct HapticCue: Equatable, Sendable {
    public var time: Double
    public var pattern: HapticPattern
    public var intensity: Double

    public init(time: Double, pattern: HapticPattern, intensity: Double) {
        self.time = time
        self.pattern = pattern
        self.intensity = intensity
    }
}

public enum Announcement: Equatable, Sendable {
    case fightIntro(FighterArchetype, round: Int)
    case rest(afterRound: Int)
    case knockout(winner: Corner)
    case decision(winner: Corner?, playerScore: Int, opponentScore: Int)
    case nextBout(FighterArchetype)
}

public enum EngineEvent: Equatable, Sendable {
    case audio(SpatialAudioCue)
    case haptic(HapticCue)
    case announcement(Announcement)
    case resolution(StrikeResolution)
}
