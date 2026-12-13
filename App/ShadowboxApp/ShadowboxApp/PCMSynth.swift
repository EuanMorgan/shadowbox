import Foundation

/// Procedural one-shots and the opponent's breath loop. Every buffer is real PCM;
/// the spatial engine places them. No sample files.
enum PCMSynth {
    static func breathing(sampleRate: Double, rate: Double, hurt: Double, fatigue: Double) -> [Float] {
        let breathRate = max(0.28, min(1.15, rate))
        let duration = 2.0 / breathRate
        var noise = WhiteNoise(seed: 0x51F0_A11)
        var filter = SVF()
        var chest: Float = 0
        return render(sampleRate: sampleRate, seconds: duration) { t, sr in
            let cycle = Float(t * breathRate)
            let phase = cycle - floor(cycle)
            let inhaling = phase < 0.46
            let local = inhaling ? phase / 0.46 : (phase - 0.46) / 0.54
            let env = sin(Float.pi * local)
            let shaped = env * env * (inhaling ? 0.62 : 1)
            let cutoff = Float(240 + hurt * 280 + fatigue * 80 + (inhaling ? 40 : 120))
            let bp = filter.process(noise.next(), cutoff: cutoff, q: 1.35, sampleRate: sr).bp
            let toneFreq = Float(118 + hurt * 70)
            chest += (toneFreq / sr) * 2 * .pi
            let voice = sin(chest) * (inhaling ? 0.08 : 0.22) * env
            let rasp = hurt > 0.35 ? filter.process(noise.next(), cutoff: 1400 + Float(hurt) * 800, q: 2.2, sampleRate: sr).bp * Float(hurt) * 0.18 * env : 0
            return (bp * 0.55 + voice + rasp) * shaped
        }
    }

    static func scuff(sampleRate: Double, intensity: Double) -> [Float] {
        var noise = WhiteNoise(seed: 0x5C0FF)
        var hp = OnePole()
        let bursts: [Float] = [0, 0.018, 0.041]
        return render(sampleRate: sampleRate, seconds: 0.09) { t, sr in
            var mix: Float = 0
            for (index, start) in bursts.enumerated() {
                let local = Float(t) - start
                guard local >= 0, local < 0.02 else { continue }
                let env = exp(-local * (90 + Float(index) * 30))
                mix += hp.highpass(noise.next(), cutoff: 1100 + Float(index) * 280, sampleRate: sr) * env
            }
            return mix * Float(0.35 + intensity * 0.4)
        }
    }

    static func weightShift(sampleRate: Double, pitch: Double) -> [Float] {
        var noise = WhiteNoise(seed: 0x5716)
        var lp = OnePole()
        let freq = Float(88 * pitch)
        return render(sampleRate: sampleRate, seconds: 0.18) { t, sr in
            let env = exp(-Float(t) * 14)
            let body = sin(2 * .pi * freq * Float(t)) * env
            let cloth = lp.lowpass(noise.next(), cutoff: 220, sampleRate: sr) * env * 0.45
            return (body * 0.55 + cloth) * 0.7
        }
    }

    static func feintInhale(sampleRate: Double) -> [Float] {
        var noise = WhiteNoise(seed: 0xFE17)
        var filter = SVF()
        return render(sampleRate: sampleRate, seconds: 0.32) { t, sr in
            let ft = Float(t)
            let attack = min(1, ft / 0.045)
            let release = exp(-max(0, ft - 0.05) * 7.5)
            let env = attack * release
            let air = filter.process(noise.next(), cutoff: 520, q: 1.6, sampleRate: sr).bp
            let chest = sin(2 * .pi * 150 * ft) * env * 0.12
            return (air * 0.5 + chest) * env
        }
    }

    static func windup(sampleRate: Double, pitch: Double) -> [Float] {
        var noise = WhiteNoise(seed: 0x111D)
        var filter = SVF()
        return render(sampleRate: sampleRate, seconds: 0.16) { t, sr in
            let ft = Float(t)
            let u = ft / 0.16
            let cutoff = 280 + u * 900 * Float(pitch)
            let env = u * u * (1 - u)
            return filter.process(noise.next(), cutoff: cutoff, q: 1.8, sampleRate: sr).bp * env * 1.4
        }
    }

    static func exhale(sampleRate: Double, pitch: Double, intensity: Double) -> [Float] {
        if pitch > 1.05 {
            return tss(sampleRate: sampleRate, intensity: intensity)
        }
        return hup(sampleRate: sampleRate, pitch: pitch, intensity: intensity)
    }

    static func whoosh(sampleRate: Double, seconds: Double, intensity: Double, pitch: Double) -> [Float] {
        let duration = max(0.09, min(0.42, seconds))
        var noise = WhiteNoise(seed: 0x1105)
        var filter = SVF()
        return render(sampleRate: sampleRate, seconds: duration) { t, sr in
            let u = Float(t / duration)
            let env = sin(.pi * u) * (1 - 0.25 * u)
            let sweep = 420 + sin(u * .pi) * 2000 * Float(pitch) 
            let bp = filter.process(noise.next(), cutoff: max(180, sweep), q: 2.4, sampleRate: sr).bp
            return bp * env * Float(0.55 + intensity * 0.5)
        }
    }

    static func thud(sampleRate: Double, intensity: Double) -> [Float] {
        var noise = WhiteNoise(seed: 0x7D0)
        var lp = OnePole()
        return render(sampleRate: sampleRate, seconds: 0.2) { t, sr in
            let ft = Float(t)
            let env = exp(-ft * 16)
            let body = sin(2 * .pi * 74 * ft) * env
            let leather = lp.lowpass(noise.next(), cutoff: 240, sampleRate: sr) * env
            return (body * 0.7 + leather * 0.4) * Float(0.5 + intensity * 0.5)
        }
    }

    static func crack(sampleRate: Double, intensity: Double) -> [Float] {
        var noise = WhiteNoise(seed: 0xC2A)
        var lp = OnePole()
        return render(sampleRate: sampleRate, seconds: 0.22) { t, sr in
            let ft = Float(t)
            let snapEnv = exp(-ft * 80)
            let snap = noise.next() * snapEnv
            let click = sin(2 * .pi * 1860 * ft) * exp(-ft * 60) * 0.35
            let sub = sin(2 * .pi * 54 * ft) * exp(-ft * 18) * 0.85
            let body = lp.lowpass(noise.next(), cutoff: 480, sampleRate: sr) * exp(-ft * 22) * 0.35
            return (snap * 0.55 + click + sub + body) * Float(0.55 + intensity * 0.5)
        }
    }

    static func whiff(sampleRate: Double) -> [Float] {
        var noise = WhiteNoise(seed: 0xA12)
        var hp = OnePole()
        return render(sampleRate: sampleRate, seconds: 0.14) { t, sr in
            let ft = Float(t)
            let env = sin(.pi * min(1, ft / 0.14))
            return hp.highpass(noise.next(), cutoff: 3200, sampleRate: sr) * env * env * 0.45
        }
    }

    static func duckWhiff(sampleRate: Double) -> [Float] {
        var noise = WhiteNoise(seed: 0xD0C)
        var filter = SVF()
        return render(sampleRate: sampleRate, seconds: 0.15) { t, sr in
            let u = Float(t / 0.15)
            let cutoff = 1700 - u * 1300
            let env = sin(.pi * u)
            return filter.process(noise.next(), cutoff: max(200, cutoff), q: 1.5, sampleRate: sr).bp * env * 0.55
        }
    }

    static func stagger(sampleRate: Double, intensity: Double) -> [Float] {
        var noise = WhiteNoise(seed: 0x57A6)
        var lp = OnePole()
        return render(sampleRate: sampleRate, seconds: 0.36) { t, sr in
            let ft = Float(t)
            let env = exp(-ft * 6.5)
            let wobble = 0.75 + 0.25 * sin(2 * .pi * 9 * ft)
            let sub = sin(2 * .pi * 46 * ft) * env * wobble
            let grit = tanh(lp.lowpass(noise.next(), cutoff: 180, sampleRate: sr) * 2.4) * env * 0.4
            return (sub * 0.8 + grit) * Float(0.6 + intensity * 0.45)
        }
    }

    static func heartbeat(sampleRate: Double, intensity: Double, pitch: Double) -> [Float] {
        let base = Float(46 * pitch)
        return render(sampleRate: sampleRate, seconds: 0.58) { t, _ in
            let ft = Float(t)
            let lub = sin(2 * .pi * base * ft) * exp(-ft * 22) * pulse(ft, start: 0, width: 0.09)
            let dub = sin(2 * .pi * (base * 0.82) * (ft - 0.16)) * exp(-max(0, ft - 0.16) * 26) * pulse(ft, start: 0.16, width: 0.07)
            return (lub * 0.9 + dub * 0.55) * Float(0.55 + intensity * 0.5)
        }
    }

    static func bell(sampleRate: Double) -> [Float] {
        var noise = WhiteNoise(seed: 0xBE11)
        let ratios: [Float] = [1, 2.01, 2.97, 4.18, 5.41, 6.79]
        let amps: [Float] = [0.5, 0.28, 0.18, 0.11, 0.07, 0.04]
        let decays: [Float] = [1.15, 1.7, 2.2, 2.9, 3.6, 4.4]
        let fundamental: Float = 698
        return render(sampleRate: sampleRate, seconds: 2.35) { t, _ in
            let ft = Float(t)
            var tone: Float = 0
            for index in ratios.indices {
                tone += sin(2 * .pi * fundamental * ratios[index] * ft) * amps[index] * exp(-ft * decays[index])
            }
            let strike = noise.next() * exp(-ft * 90) * 0.25
            return tone * 0.65 + strike
        }
    }

    static func clapper(sampleRate: Double) -> [Float] {
        var noise = WhiteNoise(seed: 0xC1A9)
        var filter = SVF()
        return render(sampleRate: sampleRate, seconds: 0.24) { t, sr in
            let ft = Float(t)
            var mix: Float = 0
            for start in [Float(0), 0.09] {
                let local = ft - start
                guard local >= 0 else { continue }
                let env = exp(-local * 38)
                let wood = filter.process(noise.next(), cutoff: 980, q: 4.5, sampleRate: sr).bp
                let knock = sin(2 * .pi * 540 * local) * exp(-local * 28)
                mix += (wood * 0.65 + knock * 0.4) * env
            }
            return mix * 0.8
        }
    }

    static func guardBreak(sampleRate: Double) -> [Float] {
        var noise = WhiteNoise(seed: 0x6B21)
        var filter = SVF()
        return render(sampleRate: sampleRate, seconds: 0.32) { t, sr in
            let ft = Float(t)
            let sub = sin(2 * .pi * 42 * ft) * exp(-ft * 10)
            let u = min(1, ft / 0.32)
            let crunch = filter.process(noise.next(), cutoff: 900 - u * 700, q: 1.2, sampleRate: sr).lp
            return (sub * 0.75 + tanh(crunch * 3) * 0.4 * exp(-ft * 8)) * 0.85
        }
    }

    static func probe(sampleRate: Double) -> [Float] {
        var noise = WhiteNoise(seed: 0x9203)
        var filter = SVF()
        return render(sampleRate: sampleRate, seconds: 0.07) { t, sr in
            let ft = Float(t)
            let env = exp(-ft * 46)
            let air = filter.process(noise.next(), cutoff: 1600, q: 2, sampleRate: sr).bp
            let tick = sin(2 * .pi * 2400 * ft) * exp(-ft * 80) * 0.3
            return (air * 0.5 + tick) * env
        }
    }

    static func opponentHurt(sampleRate: Double, intensity: Double) -> [Float] {
        var noise = WhiteNoise(seed: 0x0A17)
        var lp = OnePole()
        return render(sampleRate: sampleRate, seconds: 0.12) { t, sr in
            let ft = Float(t)
            let env = exp(-ft * 28)
            let snap = noise.next() * exp(-ft * 70)
            let body = lp.lowpass(noise.next(), cutoff: 600, sampleRate: sr) * env
            let mid = sin(2 * .pi * 210 * ft) * env * 0.35
            return (snap * 0.35 + body * 0.4 + mid) * Float(0.45 + intensity * 0.4)
        }
    }

    // MARK: - Pieces

    private static func tss(sampleRate: Double, intensity: Double) -> [Float] {
        var noise = WhiteNoise(seed: 0x755)
        var hp = OnePole()
        return render(sampleRate: sampleRate, seconds: 0.13) { t, sr in
            let ft = Float(t)
            let attack = min(1, ft / 0.008)
            let env = attack * exp(-ft * 22)
            return hp.highpass(noise.next(), cutoff: 2600, sampleRate: sr) * env * Float(0.4 + intensity * 0.35)
        }
    }

    private static func hup(sampleRate: Double, pitch: Double, intensity: Double) -> [Float] {
        var noise = WhiteNoise(seed: 0x40F)
        var filter = SVF()
        return render(sampleRate: sampleRate, seconds: 0.17) { t, sr in
            let ft = Float(t)
            let env = exp(-ft * 12) * min(1, ft / 0.012)
            let freq = Float(168 * pitch) * (1 - ft * 0.35)
            let voice = sin(2 * .pi * freq * ft)
            let breath = filter.process(noise.next(), cutoff: 780, q: 1.4, sampleRate: sr).bp
            return (voice * 0.45 + breath * 0.28) * env * Float(0.55 + intensity * 0.4)
        }
    }

    private static func pulse(_ t: Float, start: Float, width: Float) -> Float {
        let d = t - start
        guard d >= 0, d < width else { return 0 }
        return 1
    }

    private static func render(sampleRate: Double, seconds: Double, _ body: (Double, Float) -> Float) -> [Float] {
        let sr = Float(sampleRate)
        let count = max(1, Int(seconds * sampleRate))
        var samples = [Float](repeating: 0, count: count)
        var dc = DCBlock()
        var peak: Float = 0.0001
        for index in 0..<count {
            let t = Double(index) / sampleRate
            let sample = dc.process(body(t, sr))
            samples[index] = sample
            peak = max(peak, abs(sample))
        }
        let gain: Float = peak > 0.98 ? 0.9 / peak : 1
        if gain != 1 {
            for index in samples.indices {
                samples[index] *= gain
            }
        }
        return samples
    }
}

private struct WhiteNoise {
    var state: UInt32

    init(seed: UInt32) {
        state = seed == 0 ? 1 : seed
    }

    mutating func next() -> Float {
        state = state &* 1664525 &+ 1013904223
        let unit = Float(state >> 8) / Float(1 << 24)
        return unit * 2 - 1
    }
}

private struct OnePole {
    var low: Float = 0

    mutating func lowpass(_ x: Float, cutoff: Float, sampleRate: Float) -> Float {
        let a = 1 - exp(-2 * .pi * max(10, cutoff) / sampleRate)
        low += a * (x - low)
        return low
    }

    mutating func highpass(_ x: Float, cutoff: Float, sampleRate: Float) -> Float {
        x - lowpass(x, cutoff: cutoff, sampleRate: sampleRate)
    }
}

private struct SVF {
    var lp: Float = 0
    var bp: Float = 0

    mutating func process(_ x: Float, cutoff: Float, q: Float, sampleRate: Float) -> (lp: Float, bp: Float, hp: Float) {
        let limited = min(max(cutoff, 30), sampleRate * 0.45)
        var f = 2 * sin(.pi * limited / sampleRate)
        f = min(f, 0.95)
        let damp = min(max(1 / max(q, 0.2), 0.05), 1.9)
        let hp = x - lp - damp * bp
        bp += f * hp
        lp += f * bp
        return (lp, bp, hp)
    }
}

private struct DCBlock {
    var x1: Float = 0
    var y1: Float = 0

    mutating func process(_ x: Float) -> Float {
        let y = x - x1 + 0.995 * y1
        x1 = x
        y1 = y
        return y
    }
}
