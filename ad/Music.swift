import Foundation

// The ad's music, made here from nothing: no samples, no loops, nothing downloaded.
// House at 120 BPM in C. It starts small, as if from the little record in the menu bar, opens up as
// the record grows, comes in full when the needle lands, is turned up with the knob, and lands on the end card.
// It reads the picture's own timing (Timeline.swift), so a re-timed picture re-times the accents.
//
// Usage: music <out.wav>

let SR = 48000.0
let N = Int(Beat.total*SR)
let beat = 60/Beat.tempo, sixteenth = beat/4, bar = 4*beat

func hz(_ midi: Double) -> Double { 440*pow(2, (midi - 69)/12) }
func db(_ x: Double) -> Double { pow(10, x/20) }

/// Noise that is the same on every run.
struct Noise {
    var state: UInt64
    init(_ seed: UInt64) { state = seed &* 0x9E3779B97F4A7C15 &+ 0x1234567 }
    mutating func next() -> Double {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Double(state >> 11)/Double(1 << 53)*2 - 1
    }
    /// 0 to 1.
    mutating func unit() -> Double { (next() + 1)/2 }
}

struct Biquad {
    enum Kind { case low, high, band }
    var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0, z1 = 0.0, z2 = 0.0

    mutating func set(_ kind: Kind, _ frequency: Double, _ q: Double) {
        let w = 2 * .pi*min(max(frequency, 20), SR*0.45)/SR, c = cos(w), alpha = sin(w)/(2*q), a0 = 1 + alpha
        switch kind {
        case .low: b0 = (1 - c)/2; b1 = 1 - c; b2 = (1 - c)/2
        case .high: b0 = (1 + c)/2; b1 = -(1 + c); b2 = (1 + c)/2
        case .band: b0 = alpha; b1 = 0; b2 = -alpha
        }
        b0 /= a0; b1 /= a0; b2 /= a0
        a1 = -2*c/a0; a2 = (1 - alpha)/a0
    }

    mutating func run(_ x: Double) -> Double {
        let y = b0*x + z1
        z1 = b1*x - a1*y + z2
        z2 = b2*x - a2*y
        return y
    }
}

/// A sawtooth with its step smoothed, so high notes don't ring with false tones.
@inline(__always) func saw(_ phase: Double, _ dt: Double) -> Double {
    var v = 2*phase - 1
    if phase < dt { let x = phase/dt; v -= x + x - x*x - 1 }
    else if phase > 1 - dt { let x = (phase - 1)/dt; v -= x*x + x + x + 1 }
    return v
}

final class Track {
    var l = [Double](repeating: 0, count: N), r = [Double](repeating: 0, count: N)

    /// Adds a sound that starts at `time`. `voice` is given how many samples and seconds in it is, and answers left and right.
    func play(at time: Double, for seconds: Double, _ voice: (Int, Double) -> (Double, Double)) {
        let start = Int((time*SR).rounded()), count = Int(seconds*SR)
        for i in 0..<count {
            let (a, b) = voice(i, Double(i)/SR)
            let k = start + i
            if k >= 0, k < N { l[k] += a; r[k] += b }
        }
    }

    func add(_ other: Track, gain: Double = 1) {
        for k in 0..<N { l[k] += other.l[k]*gain; r[k] += other.r[k]*gain }
    }
}

// MARK: - Instruments

func kick(_ track: Track, at time: Double, gain: Double) {
    var phase = 0.0, noise = Noise(11)
    track.play(at: time, for: 0.42) { _, t in
        phase += 2 * .pi*(47 + 130*exp(-t/0.03) + 110*exp(-t/0.008))/SR
        let body = sin(phase)*exp(-t/0.13)*min(1, t/0.0015), click = noise.next()*exp(-t/0.002)*0.45
        let x = tanh((body + click)*1.8)*gain
        return (x, x)
    }
}

func clap(_ track: Track, at time: Double, gain: Double, tail: Double = 0.1, seed: UInt64) {
    var nl = Noise(seed), nr = Noise(seed &+ 77), fl = Biquad(), fr = Biquad()
    fl.set(.band, 1500, 0.9); fr.set(.band, 1650, 0.9)
    track.play(at: time, for: 0.03 + tail*5) { _, t in
        // Three quick hands, then the room.
        var e = 0.0
        for burst in [0.0, 0.011, 0.021] where t >= burst { e = max(e, exp(-(t - burst)/0.004)*0.75) }
        if t >= 0.03 { e = max(e, exp(-(t - 0.03)/tail)) }
        return (fl.run(nl.next())*e*gain*3, fr.run(nr.next())*e*gain*3)
    }
}

func hat(_ track: Track, at time: Double, gain: Double, decay: Double, seed: UInt64, pan: Double = 0) {
    var noise = Noise(seed), high = Biquad()
    high.set(.high, 7200, 0.8)
    track.play(at: time, for: decay*6) { _, t in
        let x = high.run(noise.next())*exp(-t/decay)*min(1, t/0.0005)*gain
        return (x*(1 - pan), x*(1 + pan))
    }
}

func bass(_ track: Track, at time: Double, midi: Double, length: Double, gain: Double) {
    let f = hz(midi), dt = f/SR
    var p = 0.0, sub = 0.0, low = Biquad()
    track.play(at: time, for: length + 0.12) { i, t in
        if i % 16 == 0 { low.set(.low, 320 + 2200*exp(-t/0.08), 1.4) }
        p += dt; if p >= 1 { p -= 1 }
        sub += 2 * .pi*f/SR
        let env = min(1, t/0.004)*(t < length ? 1 : exp(-(t - length)/0.025))
        let x = tanh(low.run(saw(p, dt)*0.9 + sin(sub)*0.35)*1.6)*env*gain
        return (x, x)
    }
}

/// A chord on two saws a little out of tune with each other, one to each side.
func stab(_ track: Track, at time: Double, notes: [Double], length: Double, gain: Double, ring: Double = 0.3, bright: Double = 1) {
    for (k, midi) in notes.enumerated() {
        let f = hz(midi), d1 = f*pow(2, 7.0/1200)/SR, d2 = f*pow(2, -7.0/1200)/SR
        var p1 = Double(k)*0.13, p2 = Double(k)*0.29 + 0.5, l = Biquad(), r = Biquad()
        track.play(at: time, for: length + 0.3) { i, t in
            if i % 16 == 0 { let c = (700 + 4200*exp(-t/0.11))*bright; l.set(.low, c, 0.9); r.set(.low, c, 0.9) }
            p1 += d1; if p1 >= 1 { p1 -= 1 }
            p2 += d2; if p2 >= 1 { p2 -= 1 }
            let env = min(1, t/0.003)*exp(-t/ring)*(t < length ? 1 : exp(-(t - length)/0.05))*gain
            let a = l.run(saw(p1, d1))*env, b = r.run(saw(p2, d2))*env
            return (a*0.8 + b*0.2, b*0.8 + a*0.2)
        }
    }
}

func pluck(_ track: Track, at time: Double, midi: Double, gain: Double, decay: Double = 0.22) {
    let f = hz(midi), d = f/SR
    var p = 0.0, q = 0.25, low = Biquad()
    track.play(at: time, for: decay*6) { i, t in
        if i % 16 == 0 { low.set(.low, 1500 + 6000*exp(-t/0.06), 1.1) }
        p += d; if p >= 1 { p -= 1 }
        q += d*1.006; if q >= 1 { q -= 1 }
        let half = q + 0.5 >= 1 ? q - 0.5 : q + 0.5
        let x = low.run(saw(p, d)*0.5 + (saw(q, d) - saw(half, d))*0.25)*exp(-t/decay)*min(1, t/0.002)*gain
        return (x, x)
    }
}

/// A bell for the moments a new cover lands.
func bell(_ track: Track, at time: Double, midi: Double, gain: Double, pan: Double) {
    let f = hz(midi)
    track.play(at: time, for: 1.6) { _, t in
        let x = sin(2 * .pi*f*t + 1.8*exp(-t/0.25)*sin(2 * .pi*f*3.5*t))*exp(-t/0.38)*min(1, t/0.002)*gain
        return (x*(1 - pan), x*(1 + pan))
    }
}

/// Noise through a moving band: a whoosh, a riser, a swell.
func whoosh(_ track: Track, at time: Double, length: Double, from: Double, to: Double, gain: Double, seed: UInt64, q: Double = 1.6, shape: (Double) -> Double) {
    var nl = Noise(seed), nr = Noise(seed &+ 1), l = Biquad(), r = Biquad()
    track.play(at: time, for: length) { i, t in
        let u = t/length
        if i % 16 == 0 { let f = from*pow(to/from, u); l.set(.band, f, q); r.set(.band, f*1.07, q) }
        let e = shape(u)*gain*3
        return (l.run(nl.next())*e, r.run(nr.next())*e)
    }
}

func crash(_ track: Track, at time: Double, gain: Double) {
    var nl = Noise(91), nr = Noise(92), l = Biquad(), r = Biquad()
    l.set(.high, 4500, 0.7); r.set(.high, 5000, 0.7)
    track.play(at: time, for: 2.6) { _, t in
        let e = exp(-t/0.55)*min(1, t/0.001)*gain
        return (l.run(nl.next())*e, r.run(nr.next())*e)
    }
}

// MARK: - A small room

final class Comb {
    var line: [Double], i = 0, kept = 0.0
    let feedback: Double, damp: Double
    init(_ length: Int, feedback: Double, damp: Double) { line = [Double](repeating: 0, count: length); self.feedback = feedback; self.damp = damp }
    func run(_ x: Double) -> Double {
        let y = line[i]
        kept = y*(1 - damp) + kept*damp
        line[i] = x + kept*feedback
        i = (i + 1) % line.count
        return y
    }
}

final class AllPass {
    var line: [Double], i = 0
    init(_ length: Int) { line = [Double](repeating: 0, count: length) }
    func run(_ x: Double) -> Double {
        let held = line[i], y = held - x
        line[i] = x + held*0.5
        i = (i + 1) % line.count
        return y
    }
}

func room(_ input: [Double], spread: Int) -> [Double] {
    let combs = [1116, 1188, 1277, 1356, 1422, 1491, 1557, 1617].map { Comb($0*480/441 + spread, feedback: 0.8, damp: 0.35) }
    let passes = [556, 441, 341, 225].map { AllPass($0 + spread) }
    return input.map { x in
        var sum = 0.0
        for comb in combs { sum += comb.run(x*0.015) }
        for pass in passes { sum = pass.run(sum) }
        return sum
    }
}

// MARK: - The song

@main
struct Music {
    static func main() {
        let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "music.wav"
        let drums = Track(), claps = Track(), low = Track(), chords = Track(), lead = Track(), effects = Track(), crackle = Track()

        //                     bass   chord
        let harmony: [(Double, [Double])] = [
            (48, [55, 59, 60, 64]),   // C maj7   the little record
            (43, [55, 60, 62, 65]),   // G7 sus   it grows
            (45, [57, 60, 64, 67]),   // A m7     the needle lands
            (41, [57, 60, 64, 65]),   // F maj7
            (50, [57, 60, 62, 65]),   // D m7
            (43, [55, 60, 62, 65]),   // G7 sus, then G7
            (48, [55, 59, 62, 64]),   // C maj9   the end card
        ]
        // The tune, as (sixteenth in the bar, note).
        let tune: [Int: [(Int, Double)]] = [
            2: [(0, 76), (3, 79), (6, 81), (8, 79), (11, 76), (14, 79)],
            3: [(0, 81), (3, 79), (6, 76), (8, 72), (11, 76), (14, 79)],
            4: [(0, 77), (3, 76), (6, 74), (8, 69), (11, 74), (14, 77)],
            5: [(0, 79), (3, 77), (6, 74), (8, 71), (10, 74), (12, 79), (13, 83), (14, 86), (15, 91)],
            6: [(6, 79), (8, 76), (11, 79), (14, 84)],
        ]
        let landing = Beat.sweep3, last = 14.0
        var kicks = [Double]()

        for b in 0..<7 {
            let start = Double(b)*bar, (root, notes) = harmony[b], full = b >= 2
            for step in 0..<16 {
                let t = start + Double(step)*sixteenth, onBeat = step % 4 == 0, quarter = step/4
                // In the second half of the bar before the end card the drum roll takes the clap's place.
                let rolling = b == 5 && step >= 8
                // The last eighth before the needle lands is left empty.
                let held = b == 1 && step >= 14

                if onBeat || (b == 5 && step == 14), !held { kick(drums, at: t, gain: 0.8); kicks.append(t) }
                if onBeat, quarter % 2 == 1, !rolling, !held { clap(claps, at: t, gain: 0.44, seed: UInt64(b*16 + step)) }
                if !held {
                    if full {
                        hat(drums, at: t, gain: [0.16, 0.06, 0.11, 0.06][step % 4], decay: 0.02, seed: UInt64(300 + b*16 + step), pan: step % 2 == 0 ? -0.15 : 0.15)
                        if step % 4 == 2 { hat(drums, at: t, gain: 0.19, decay: 0.085, seed: UInt64(700 + b*16 + step), pan: 0.1) }
                    } else if step % 2 == 0 {
                        hat(drums, at: t, gain: 0.13, decay: 0.02, seed: UInt64(300 + b*16 + step))
                    }
                }

                // Bass on the off-beats, with an octave pop after each one.
                if !held {
                    if step % 4 == 2 { bass(low, at: t, midi: root, length: 0.11, gain: 0.5) }
                    if full, step % 4 == 3, step < 15 { bass(low, at: t, midi: root + 12, length: 0.06, gain: 0.38) }
                    if full, b < 6, step == 15 { bass(low, at: t, midi: root + 7, length: 0.07, gain: 0.4) }
                }

                // The chords push against the beat: 3 + 3 + 4 + 3 + 3 sixteenths.
                if [0, 3, 6, 10, 13].contains(step), !held {
                    let chord = b == 5 && step >= 8 ? [55.0, 59, 62, 65] : notes
                    stab(chords, at: t, notes: chord, length: 0.14, gain: 0.14)
                }
            }
            for (step, note) in tune[b] ?? [] { pluck(lead, at: start + Double(step)*sixteenth, midi: note, gain: 0.3) }
        }

        // Drum rolls into the two arrivals: the needle, and the end card.
        for (k, t) in stride(from: 3.0, to: 3.74, by: sixteenth).enumerated() {
            clap(claps, at: t, gain: 0.1 + 0.035*Double(k), tail: 0.04, seed: UInt64(900 + k))
        }
        let roll = [11.0, 11.25, 11.5, 11.625, 11.75, 11.8125, 11.875, 11.9375]
        for (k, t) in roll.enumerated() { clap(claps, at: t, gain: 0.2 + 0.04*Double(k), tail: 0.045, seed: UInt64(950 + k)) }

        // The needle: a swell as the arm swings over, a thump and a burst of crackle as it lands.
        whoosh(effects, at: Beat.armSwings, length: Beat.armLands - Beat.armSwings, from: 2500, to: 9000, gain: 0.1, seed: 21) { pow($0, 3) }
        var thump = 0.0
        effects.play(at: Beat.armLands, for: 0.2) { _, t in
            thump += 2 * .pi*(62 + 60*exp(-t/0.02))/SR
            let x = sin(thump)*exp(-t/0.06)*0.5
            return (x, x)
        }

        // A new cover: a quick lift of air and a bell.
        for (k, t) in [Beat.sweep1, Beat.sweep2].enumerated() {
            whoosh(effects, at: t - 0.04, length: 0.5, from: 500, to: 7000, gain: 0.09, seed: UInt64(31 + k)) { pow(sin(.pi*$0), 2) }
            bell(effects, at: t, midi: k == 0 ? 88 : 91, gain: 0.07, pan: k == 0 ? -0.3 : 0.3)
            bell(effects, at: t + 0.125, midi: k == 0 ? 91 : 96, gain: 0.04, pan: k == 0 ? 0.3 : -0.3)
        }

        // Scrubbing: a soft tick as the pointer takes hold and lets go, and the song rushing by under the drag.
        for (t, pitch) in [(Beat.press, 1.0), (Beat.release, 0.8)] {
            effects.play(at: t, for: 0.05) { _, s in
                let x = sin(2 * .pi*(300 + 700*exp(-s/0.006))*pitch*s)*exp(-s/0.012)*0.16
                return (x, x)
            }
        }
        var zl = Noise(41), zr = Noise(42), bl = Biquad(), br = Biquad()
        effects.play(at: Beat.press, for: Beat.dragTo - Beat.press + 0.1) { i, s in
            let t = Beat.press + s
            let turned = (Motion.progress(t) - Motion.progress(t - 0.02))/0.02
            if i % 16 == 0 { let f = 500*pow(9, Motion.progress(t)/Motion.letGoAt); bl.set(.band, f, 2.2); br.set(.band, f*1.1, 2.2) }
            let e = min(1, abs(turned)/0.6)*0.2
            return (bl.run(zl.next())*e, br.run(zr.next())*e)
        }

        // Turning it up: air rising into the end card.
        whoosh(effects, at: Beat.knobFrom - 0.4, length: landing - Beat.knobFrom + 0.4, from: 350, to: 9500, gain: 0.42, seed: 51, q: 1.3) { pow($0, 1.7) }

        // The end card: a low boom, a cymbal, the home chord held, and the tune's last note.
        var boom = 0.0
        effects.play(at: landing, for: 1.4) { _, t in
            boom += 2 * .pi*(38 + 45*exp(-t/0.09))/SR
            let x = tanh(sin(boom)*1.5)*exp(-t/0.4)*0.5
            return (x, x)
        }
        crash(effects, at: landing, gain: 0.2)
        stab(chords, at: landing, notes: [48, 55, 59, 62, 64, 67, 72], length: 1.7, gain: 0.1, ring: 1.4, bright: 0.8)
        pluck(lead, at: landing, midi: 84, gain: 0.3, decay: 0.5)
        pluck(lead, at: landing, midi: 88, gain: 0.22, decay: 0.5)
        // The last hit, as the address finishes typing.
        kick(drums, at: last, gain: 0.85); kicks.append(last)
        crash(effects, at: last, gain: 0.1)
        bass(low, at: last, midi: 36, length: 0.5, gain: 0.5)
        stab(chords, at: last, notes: [48, 55, 59, 62, 64, 67], length: 0.5, gain: 0.13, ring: 0.7)
        pluck(lead, at: last, midi: 84, gain: 0.3, decay: 0.45)

        // A record's crackle: thick while the song is small, faint once it is playing.
        var dust = Noise(61), ring = Biquad(), hiss = Biquad()
        ring.set(.band, 3200, 1.1); hiss.set(.band, 5200, 0.5)
        var next = 0.0
        crackle.play(at: 0, for: Beat.total) { _, t in
            let thick = t < Beat.armLands ? 1.0 : (t < Beat.armLands + 0.35 ? 2.2 : 0.3)
            var x = 0.0
            if t >= next {
                x = (dust.unit() > 0.5 ? 1 : -1)*(0.25 + 0.75*dust.unit())
                next = t - log(max(1e-6, dust.unit()))/(16*thick)
            }
            let y = ring.run(x)*0.5*min(1, thick) + hiss.run(dust.next())*0.006*min(1, thick)
            return (y, y*0.9)
        }

        // The kick pushes the rest down for a moment, which is what makes it bounce.
        var duck = [Double](repeating: 1, count: N)
        for t in kicks {
            let start = Int(t*SR)
            for i in 0..<Int(0.35*SR) where start + i < N {
                let s = Double(i)/SR
                duck[start + i] = min(duck[start + i], 1 - 0.62*min(1, s/0.004)*exp(-s/0.1))
            }
        }
        for k in 0..<N {
            low.l[k] *= duck[k]; low.r[k] *= duck[k]
            chords.l[k] *= duck[k]; chords.r[k] *= duck[k]
            let soft = 0.5 + 0.5*duck[k]
            lead.l[k] *= soft; lead.r[k] *= soft
        }

        // The tune answers itself from side to side, three sixteenths later.
        let gap = Int(3*sixteenth*SR)
        var tone = Biquad(), tone2 = Biquad()
        tone.set(.low, 3800, 0.7); tone2.set(.low, 3800, 0.7)
        var echoL = [Double](repeating: 0, count: N), echoR = [Double](repeating: 0, count: N)
        for k in gap..<N {
            echoL[k] = tone.run(lead.r[k - gap]*0.42 + echoR[k - gap]*0.36)
            echoR[k] = tone2.run(lead.l[k - gap]*0.3 + echoL[k - gap]*0.36)
        }
        for k in 0..<N { lead.l[k] += echoL[k]; lead.r[k] += echoR[k] }

        // The song as it is heard: small at first, opening as the record grows, held for a breath before
        // the needle lands, and turned down then up with the knob.
        let small = Camera.at(1.9).z, grown = Camera.at(Beat.plinthOpen).z
        var highL = Biquad(), highR = Biquad(), lowL = Biquad(), lowR = Biquad()
        var dryL = [Double](repeating: 0, count: N), dryR = [Double](repeating: 0, count: N)
        var sendL = [Double](repeating: 0, count: N), sendR = [Double](repeating: 0, count: N)
        for k in 0..<N {
            let t = Double(k)/SR
            let breath = t < Beat.armLands ? 1 - ramp(t, Beat.armLands - 0.25, Beat.armLands - 0.235) : 1
            let l = (drums.l[k] + claps.l[k] + low.l[k] + chords.l[k] + lead.l[k])*breath
            let r = (drums.r[k] + claps.r[k] + low.r[k] + chords.r[k] + lead.r[k])*breath
            dryL[k] = l; dryR[k] = r
            sendL[k] = (claps.l[k]*0.5 + chords.l[k]*0.55 + lead.l[k]*0.6)*breath + effects.l[k]*0.5
            sendR[k] = (claps.r[k]*0.5 + chords.r[k]*0.55 + lead.r[k]*0.6)*breath + effects.r[k]*0.5
        }
        let wetL = room(sendL, spread: 0), wetR = room(sendR, spread: 23)

        var mixL = [Double](repeating: 0, count: N), mixR = [Double](repeating: 0, count: N)
        for k in 0..<N {
            let t = Double(k)/SR
            // 0 while the record is the size of a menu bar icon, 1 once it is the deck.
            let playing = t >= Beat.armLands
            let open = playing ? 1 : min(1, max(0, log(Camera.at(t).z/small)/log(grown/small)))
            // 1 with the volume low, before the knob is turned; 0 once it is up.
            let knob = (Motion.volume(t) - Motion.volume(0))/(Motion.volume(Beat.total) - Motion.volume(0))
            let quiet = t < landing ? inOutCubic(ramp(t, Beat.release + 0.1, Beat.knobFrom - 0.1))*(1 - knob) : 0
            if k % 16 == 0 {
                let floor = playing ? 22 : 520*pow(170.0/520, open)
                let ceiling = playing ? 19000*pow(1500.0/19000, quiet) : 2400*pow(12000.0/2400, open)
                highL.set(.high, floor, 0.7); highR.set(.high, floor, 0.7)
                lowL.set(.low, ceiling, 0.8); lowR.set(.low, ceiling, 0.8)
            }
            let level = db((playing ? 0 : 1 + open) - 4.5*quiet)
            let l = lowL.run(highL.run(dryL[k] + wetL[k]*0.9))*level, r = lowR.run(highR.run(dryR[k] + wetR[k]*0.9))*level
            // Nothing is left ringing at the very end.
            let close = 1 - ramp(t, Beat.total - 0.35, Beat.total - 0.02)
            mixL[k] = tanh((l + effects.l[k] + crackle.l[k])*1.15)*close
            mixR[k] = tanh((r + effects.r[k] + crackle.r[k])*1.15)*close
        }

        var peak = 0.0
        for k in 0..<N { peak = max(peak, abs(mixL[k]), abs(mixR[k])) }
        let trim = 0.89/peak

        // A stereo WAV of 32-bit floats.
        var data = Data()
        func put<T>(_ value: T) { withUnsafeBytes(of: value) { data.append(contentsOf: $0) } }
        let bytes = UInt32(N*8)
        data.append(contentsOf: Array("RIFF".utf8)); put(36 + bytes); data.append(contentsOf: Array("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(3)); put(UInt16(2)); put(UInt32(SR)); put(UInt32(SR)*8); put(UInt16(8)); put(UInt16(32))
        data.append(contentsOf: Array("data".utf8)); put(bytes)
        var samples = [Float](repeating: 0, count: N*2)
        for k in 0..<N { samples[2*k] = Float(mixL[k]*trim); samples[2*k + 1] = Float(mixR[k]*trim) }
        samples.withUnsafeBytes { data.append(contentsOf: $0) }
        try! data.write(to: URL(fileURLWithPath: out))
        print(String(format: "wrote %@: %.1f s, %d kicks, peak before trim %.2f", out, Beat.total, kicks.count, peak))
    }
}
