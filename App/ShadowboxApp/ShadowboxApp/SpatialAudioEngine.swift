import AVFoundation
import ShadowboxCore

/// Headphones-first 3D mixer. Opponent cues sit on an HRTF environment node.
/// The listener faces down -Z in AVFoundation space; the bout's +Z (straight ahead)
/// is flipped on the way in.
final class SpatialAudioEngine {
    private let engine = AVAudioEngine()
    private let environment = AVAudioEnvironmentNode()
    private let breath = AVAudioPlayerNode()
    private var voices: [Voice] = []
    private var sampleRate: Double = 48_000
    private var mono: AVAudioFormat?
    private var started = false
    private var breathBucket = Int.min
    private var observers: [NSObjectProtocol] = []

    func start() {
        guard !started else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.allowBluetoothA2DP])
            try session.setPreferredSampleRate(48_000)
            try session.setPreferredIOBufferDuration(0.005)
            try session.setActive(true)
        } catch {
            return
        }

        let hardware = engine.outputNode.outputFormat(forBus: 0).sampleRate
        sampleRate = hardware > 8_000 ? hardware : 48_000
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 1) else { return }
        mono = format

        engine.attach(environment)
        engine.attach(breath)
        engine.connect(breath, to: environment, format: format)
        engine.connect(environment, to: engine.mainMixerNode, format: nil)

        breath.renderingAlgorithm = .HRTFHQ
        breath.reverbBlend = 0.22
        breath.volume = 0.62

        environment.listenerPosition = AVAudio3DPoint(x: 0, y: 0, z: 0)
        environment.listenerVectorOrientation = AVAudio3DVectorOrientation(
            forward: AVAudio3DVector(x: 0, y: 0, z: -1),
            up: AVAudio3DVector(x: 0, y: 1, z: 0)
        )
        environment.distanceAttenuationParameters.distanceAttenuationModel = .inverse
        environment.distanceAttenuationParameters.referenceDistance = 0.55
        environment.distanceAttenuationParameters.maximumDistance = 8
        environment.distanceAttenuationParameters.rolloffFactor = 1.15
        environment.reverbParameters.loadFactoryReverbPreset(.mediumRoom)
        environment.reverbParameters.level = -8
        engine.mainMixerNode.outputVolume = 0.95

        voices = (0..<12).map { _ in
            let voice = Voice()
            engine.attach(voice.node)
            engine.connect(voice.node, to: environment, format: format)
            voice.node.renderingAlgorithm = .HRTFHQ
            voice.node.reverbBlend = 0.12
            return voice
        }

        engine.prepare()
        do {
            try engine.start()
        } catch {
            return
        }
        started = true
        observeSession()
    }

    func stop() {
        started = false
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
        breath.stop()
        voices.forEach { $0.node.stop() }
        engine.stop()
        breathBucket = Int.min
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }

    func play(_ events: [EngineEvent]) {
        guard started else { return }
        for event in events {
            guard case .audio(let cue) = event, cue.kind != .breathing else { continue }
            playCue(cue)
        }
    }

    func syncBreath(_ snapshot: CombatSnapshot) {
        guard started else { return }
        breath.position = point(snapshot.opponentPosition)
        let hurt = min(1, max(0, snapshot.opponentHurt))
        let fatigue = min(1, max(0, 1 - snapshot.opponentStamina / 100))
        let bucket = Int((hurt * 10).rounded()) * 20 + Int((fatigue * 6).rounded())
        guard bucket != breathBucket else { return }
        breathBucket = bucket
        let rate = 0.32 + hurt * 0.4 + fatigue * 0.18
        scheduleBreath(PCMSynth.breathing(sampleRate: sampleRate, rate: rate, hurt: hurt, fatigue: fatigue))
    }

    func updateTravels(dt: Double) {
        guard started, dt > 0 else { return }
        for voice in voices {
            guard var travel = voice.travel else { continue }
            travel.elapsed += dt
            let u = min(1, travel.elapsed / max(travel.duration, 0.01))
            let eased = u * u * (3 - 2 * u)
            voice.node.position = mix(travel.from, travel.to, Float(eased))
            if u >= 1 {
                voice.travel = nil
            } else {
                voice.travel = travel
            }
        }
    }

    /// Yaw in radians, positive when the head turns left. Zero keeps the gym locked to the nose.
    func setListenerYaw(_ yaw: Double) {
        guard started else { return }
        let angle = Float(yaw)
        environment.listenerVectorOrientation = AVAudio3DVectorOrientation(
            forward: AVAudio3DVector(x: -sin(angle), y: 0, z: -cos(angle)),
            up: AVAudio3DVector(x: 0, y: 1, z: 0)
        )
    }

    // MARK: - Voices

    private final class Voice {
        let node = AVAudioPlayerNode()
        var busy = false
        var generation = 0
        var travel: Travel?
    }

    private struct Travel {
        var from: AVAudio3DPoint
        var to: AVAudio3DPoint
        var elapsed: Double
        var duration: Double
    }

    private func playCue(_ cue: SpatialAudioCue) {
        let samples = samples(for: cue)
        guard !samples.isEmpty, let buffer = buffer(samples) else { return }
        let voice = claimVoice()
        voice.generation += 1
        let generation = voice.generation
        voice.node.stop()
        let origin = point(cue.position)
        voice.node.position = origin
        voice.node.volume = Float(0.4 + 0.6 * min(1, max(0.05, cue.intensity)))
        voice.node.reverbBlend = cue.position.z < 0.4 ? 0.05 : 0.16
        if let destination = cue.travelTo, cue.travelDuration > 0 {
            voice.travel = Travel(
                from: origin,
                to: point(destination),
                elapsed: 0,
                duration: cue.travelDuration
            )
        } else {
            voice.travel = nil
        }
        voice.busy = true
        voice.node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak voice] _ in
            DispatchQueue.main.async {
                guard let voice, voice.generation == generation else { return }
                voice.busy = false
                voice.travel = nil
            }
        }
        voice.node.play()
    }

    private func claimVoice() -> Voice {
        if let free = voices.first(where: { !$0.busy }) {
            return free
        }
        return voices[0]
    }

    private func scheduleBreath(_ samples: [Float]) {
        guard let buffer = buffer(samples) else { return }
        breath.stop()
        breath.scheduleBuffer(buffer, at: nil, options: .loops)
        breath.play()
    }

    private func samples(for cue: SpatialAudioCue) -> [Float] {
        switch cue.kind {
        case .breathing:
            return []
        case .footworkScuff:
            return PCMSynth.scuff(sampleRate: sampleRate, intensity: cue.intensity)
        case .weightShift:
            return PCMSynth.weightShift(sampleRate: sampleRate, pitch: cue.pitch)
        case .feintInhale:
            return PCMSynth.feintInhale(sampleRate: sampleRate)
        case .punchWindup:
            return PCMSynth.windup(sampleRate: sampleRate, pitch: cue.pitch)
        case .punchExhale:
            return PCMSynth.exhale(sampleRate: sampleRate, pitch: cue.pitch, intensity: cue.intensity)
        case .gloveWhoosh:
            return PCMSynth.whoosh(
                sampleRate: sampleRate,
                seconds: cue.travelDuration > 0 ? cue.travelDuration : 0.18,
                intensity: cue.intensity,
                pitch: cue.pitch
            )
        case .cleanSlipWhiff:
            return PCMSynth.whiff(sampleRate: sampleRate)
        case .duckWhiff:
            return PCMSynth.duckWhiff(sampleRate: sampleRate)
        case .guardThud:
            return PCMSynth.thud(sampleRate: sampleRate, intensity: cue.intensity)
        case .guardBreak:
            return PCMSynth.guardBreak(sampleRate: sampleRate)
        case .cleanCounterCrack:
            return PCMSynth.crack(sampleRate: sampleRate, intensity: cue.intensity)
        case .probeSnap:
            return PCMSynth.probe(sampleRate: sampleRate)
        case .playerHitStagger:
            return PCMSynth.stagger(sampleRate: sampleRate, intensity: cue.intensity)
        case .opponentHurt:
            return PCMSynth.opponentHurt(sampleRate: sampleRate, intensity: cue.intensity)
        case .lowStaminaHeartbeat:
            return PCMSynth.heartbeat(sampleRate: sampleRate, intensity: cue.intensity, pitch: cue.pitch)
        case .bell:
            return PCMSynth.bell(sampleRate: sampleRate)
        case .tenSecondClapper:
            return PCMSynth.clapper(sampleRate: sampleRate)
        }
    }

    private func buffer(_ samples: [Float]) -> AVAudioPCMBuffer? {
        guard let mono, !samples.isEmpty else { return nil }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData else { return nil }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        for index in samples.indices {
            channel[0][index] = samples[index]
        }
        return buffer
    }

    private func point(_ position: Vec3) -> AVAudio3DPoint {
        AVAudio3DPoint(
            x: Float(position.x),
            y: Float(position.y - 1.45),
            z: Float(-position.z)
        )
    }

    private func mix(_ a: AVAudio3DPoint, _ b: AVAudio3DPoint, _ t: Float) -> AVAudio3DPoint {
        AVAudio3DPoint(
            x: a.x + (b.x - a.x) * t,
            y: a.y + (b.y - a.y) * t,
            z: a.z + (b.z - a.z) * t
        )
    }

    private func observeSession() {
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: .main
        ) { [weak self] _ in
            self?.restartIfNeeded()
        })
        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] note in
            self?.handleInterruption(note)
        })
    }

    private func restartIfNeeded() {
        guard started, !engine.isRunning else { return }
        try? engine.start()
        if breathBucket != Int.min {
            breath.play()
        }
    }

    private func handleInterruption(_ note: Notification) {
        guard started,
              let info = note.userInfo,
              let raw = info[AVAudioSessionInterruptionTypeKey] as? NSNumber,
              let type = AVAudioSession.InterruptionType(rawValue: raw.uintValue) else { return }
        if type == .ended {
            try? AVAudioSession.sharedInstance().setActive(true)
            restartIfNeeded()
        }
    }
}
