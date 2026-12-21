import Foundation
import CoreGraphics

// The ad's timing, shared by the picture (Ad.swift) and the music (Music.swift).

// MARK: - Beats

/// Every time in the ad, in seconds. Re-timing the ad is a change here.
enum Beat {
    static let total = 15.0
    static let fps = 30.0
    /// The music's tempo. The beats marked "on the beat" below fall on its half-second grid.
    static let tempo = 120.0

    // 1. The menu bar.
    static let line1In = 0.0
    static let barLeaves = 1.85, barGone = 2.95

    // 2. The whole deck. The needle lands on the beat, where the music comes in full.
    static let plinthOpens = 2.5, plinthOpen = 3.4
    static let line2In = 3.0, line2Out = 4.6
    static let armSwings = 3.32, armLands = 4.0, armDown = 4.16
    static let rimFills = 3.4, rimFilled = 4.7

    // 3. Colours from the cover. Each cover lands on the beat.
    static let sweep1 = 5.0, sweep2 = 6.0, sweepTime = 1.1
    static let line3In = 5.1, line3Out = 7.15

    // 4. Scrubbing. The press is on the beat.
    static let line4In = 7.6, line4Out = 9.85
    static let pointerIn = 7.6, press = 8.0, dragFrom = 8.2, dragTo = 9.5, release = 9.6, pointerOut = 10.4

    // 5. Volume.
    static let line5In = 10.4, line5Out = 11.6
    static let knobFrom = 10.6, knobTo = 11.75

    // 6. The end card, on the beat.
    static let sweep3 = 12.0, sweep3Time = 1.0
    static let artMoves = 12.12, artLands = 13.15
    static let nameIn = 12.65, tagIn = 12.85, pillIn = 13.0, smallIn = 13.25
    static let typeFrom = 13.4, typeTo = 14.0
}

// MARK: - Easing

func ramp(_ t: Double, _ from: Double, _ to: Double) -> Double { min(1, max(0, (t - from)/(to - from))) }
func outCubic(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
func outQuart(_ x: Double) -> Double { 1 - pow(1 - x, 4) }
func outQuint(_ x: Double) -> Double { 1 - pow(1 - x, 5) }
func inCubic(_ x: Double) -> Double { x*x*x }
func inOutCubic(_ x: Double) -> Double { x < 0.5 ? 4*x*x*x : 1 - pow(-2*x + 2, 3)/2 }
func inOutSine(_ x: Double) -> Double { -(cos(.pi*x) - 1)/2 }
func mix(_ a: Double, _ b: Double, _ e: Double) -> Double { a + (b - a)*e }
func mix(_ a: CGPoint, _ b: CGPoint, _ e: Double) -> CGPoint { CGPoint(x: mix(a.x, b.x, e), y: mix(a.y, b.y, e)) }

/// A smooth curve through points that never overshoots them, so a move never doubles back.
struct Curve {
    let x: [Double], y: [Double], m: [Double]

    init(_ points: [(Double, Double)]) {
        let x = points.map(\.0), y = points.map(\.1)
        self.x = x; self.y = y
        let n = x.count
        let d = (0..<n - 1).map { (y[$0 + 1] - y[$0])/(x[$0 + 1] - x[$0]) }
        var m = [Double](repeating: 0, count: n)
        m[0] = d[0]; m[n - 1] = d[n - 2]
        for i in 1..<n - 1 where d[i - 1]*d[i] > 0 {
            let before = x[i] - x[i - 1], after = x[i + 1] - x[i]
            let w1 = 2*after + before, w2 = after + 2*before
            m[i] = (w1 + w2)/(w1/d[i - 1] + w2/d[i])
        }
        self.m = m
    }

    func callAsFunction(_ t: Double) -> Double {
        if t <= x[0] { return y[0] }
        if t >= x[x.count - 1] { return y[y.count - 1] }
        var i = 0
        while t > x[i + 1] { i += 1 }
        let h = x[i + 1] - x[i], s = (t - x[i])/h
        return (1 + 2*s)*(1 - s)*(1 - s)*y[i] + s*(1 - s)*(1 - s)*h*m[i] + s*s*(3 - 2*s)*y[i + 1] + s*s*(s - 1)*h*m[i + 1]
    }
}

// MARK: - Camera

/// The camera puts the panel point `c` on the stage point `a`, at `z` stage points to a panel point.
struct Camera {
    var c: CGPoint, a: CGPoint, z: Double

    func screen(_ p: CGPoint) -> CGPoint { CGPoint(x: a.x + z*(p.x - c.x), y: a.y + z*(p.y - c.y)) }

    /// One move for the whole ad: in on the menu bar's record, out to the deck, on to the rim, down to the knob.
    //   time  panel point   stage point       zoom
    static let keys: [[Double]] = [
        [0.0,  136, 172,  540,   960,     0.44],
        [0.5,  136, 172,  540,   960,     0.50],
        [1.9,  136, 172,  540,   960,     0.53],
        [2.35, 136, 172,  536,   972,     1.05],
        [2.8,  136, 172,  528,   996,     2.25],
        [3.4,  136, 172,  522.6, 1009.4,  2.86],
        [4.8,  136, 172,  522.6, 1009.4,  2.95],
        [7.2,  136, 172,  522.6, 1009.4,  3.12],
        [7.6,  138, 200,  530,   1025,    3.6],
        [8.2,  141, 247,  540,   1050,    4.25],
        [9.8,  141, 247,  540,   1050,    4.4],
        [10.7, 232, 324,  540,   1110,    10.4],
        [11.9, 232, 324,  540,   1110,    11.4],
        [13.4, 232, 324,  540,   1110,    17],
    ]
    static let curves: [Curve] = (1...5).map { column in
        Curve(keys.map { ($0[0], column == 5 ? log($0[column]) : $0[column]) })
    }

    static func at(_ t: Double) -> Camera {
        let v = curves.map { $0(t) }
        return Camera(c: CGPoint(x: v[0], y: v[1]), a: CGPoint(x: v[2], y: v[3]), z: exp(v[4]))
    }
}

// MARK: - What moves on the deck

enum Motion {
    static let spindle = CGPoint(x: 136, y: 172), knob = CGPoint(x: 232, y: 324)
    /// The rim's coloured arc, as a radius on the panel.
    static let rimRadius = 111.0
    /// Where the pointer takes hold of the rim, and where it lets go, as turns from the top.
    static let grabAt = 0.27, letGoAt = 0.46

    static func rim(_ turn: Double) -> CGPoint {
        CGPoint(x: spindle.x + rimRadius*sin(turn*2 * .pi), y: spindle.y - rimRadius*cos(turn*2 * .pi))
    }

    static func dragged(_ t: Double) -> Double { (letGoAt - grabAt)*inOutSine(ramp(t, Beat.dragFrom, Beat.dragTo)) }

    /// How far round the rim is filled.
    static func progress(_ t: Double) -> Double {
        // The first song is 1:46 in when the deck opens, and the rim runs round to it as it does in the app.
        if t < Beat.sweep1 { return 0.34*outCubic(ramp(t, Beat.rimFills, Beat.rimFilled)) }
        // A new song starts from the top.
        if t < Beat.press { return 0.34*(1 - inOutCubic(ramp(t, Beat.sweep1, Beat.sweep1 + 1.0))) }
        // A press on the rim jumps to that point; then the rim follows the drag.
        return grabAt*outCubic(ramp(t, Beat.press, Beat.press + 0.2)) + dragged(t)
    }

    /// The pointer's tip, on the panel.
    static func pointer(_ t: Double) -> CGPoint {
        if t < Beat.press { return mix(CGPoint(x: 310, y: 150), rim(grabAt), outCubic(ramp(t, Beat.pointerIn, Beat.press - 0.04))) }
        if t < Beat.release + 0.05 { return rim(grabAt + dragged(t)) }
        return mix(rim(letGoAt), CGPoint(x: 176, y: 470), inCubic(ramp(t, Beat.release + 0.05, Beat.pointerOut)))
    }

    static func volume(_ t: Double) -> Double { 38 + 48*inOutCubic(ramp(t, Beat.knobFrom, Beat.knobTo)) }
}
