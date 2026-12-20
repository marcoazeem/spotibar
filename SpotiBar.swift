import SwiftUI
import AppKit
import CoreImage

struct Track {
    var title = "Spotify is closed", artist = "Open Spotify to connect", cover = ""
    var playing = false, connected = false
    var position = 0.0, duration = 0.0, volume = 0.0

    static func parse(_ output: String) -> Track {
        let fields = output.trimmingCharacters(in: .newlines).components(separatedBy: "\n")
        if fields.first == "offline" { return Track() }
        if fields.first == "idle" { return Track(title: "Ready to play", artist: "Choose a song in Spotify") }
        guard fields.count >= 7, ["playing","paused"].contains(fields[0]) else {
            return Track(title: "Can't read Spotify", artist: output.contains("-1743") ?
                "Allow SpotiBar in Privacy & Security → Automation" : "Check Spotify and Automation access")
        }
        return Track(title: fields.dropFirst(6).joined(separator: " "), artist: fields[5], cover: fields[4],
                     playing: fields[0] == "playing", connected: true,
                     position: Double(fields[1].replacingOccurrences(of: ",", with: ".")) ?? 0,
                     duration: (Double(fields[2]) ?? 0)/1000, volume: Double(fields[3]) ?? 0)
    }
}

/// A colour in OKLab, where distance, lightness and chroma track what the eye sees.
struct Lab {
    var l = 0.0, a = 0.0, b = 0.0
    var chroma: Double { hypot(a, b) }

    init(l: Double = 0, a: Double = 0, b: Double = 0) { self.l = l; self.a = a; self.b = b }

    init(red: Double, green: Double, blue: Double) {
        func linear(_ c: Double) -> Double { c <= 0.04045 ? c/12.92 : pow((c + 0.055)/1.055, 2.4) }
        let r = linear(red), g = linear(green), b = linear(blue)
        let x = cbrt(0.4122214708*r + 0.5363325363*g + 0.0514459929*b)
        let y = cbrt(0.2119034982*r + 0.6806995451*g + 0.1073969566*b)
        let z = cbrt(0.0883024619*r + 0.2817188376*g + 0.6299787005*b)
        l = 0.2104542553*x + 0.7936177850*y - 0.0040720468*z
        a = 1.9779984951*x - 2.4285922050*y + 0.4505937099*z
        self.b = 0.0259040371*x + 0.7827717662*y - 0.8086757660*z
    }

    /// Hue and chroma separate colours better than shade does, so lightness counts for less.
    func distance(to other: Lab) -> Double {
        let dl = l - other.l, da = a - other.a, db = b - other.b
        return 0.4*dl*dl + da*da + db*db
    }

    /// The nearest sRGB colour, easing chroma down until it fits the gamut.
    var color: Color {
        var fit = self
        while true {
            let x = fit.l + 0.3963377774*fit.a + 0.2158037573*fit.b
            let y = fit.l - 0.1055613458*fit.a - 0.0638541728*fit.b
            let z = fit.l - 0.0894841775*fit.a - 1.2914855480*fit.b
            let (p, q, r) = (x*x*x, y*y*y, z*z*z)
            let rgb = [4.0767416621*p - 3.3077115913*q + 0.2309699292*r,
                       -1.2684380046*p + 2.6097574011*q - 0.3413193965*r,
                       -0.0041960863*p - 0.7034186147*q + 1.7076147010*r]
            if fit.chroma < 0.002 || rgb.allSatisfy({ $0 > -0.001 && $0 < 1.001 }) {
                let s = rgb.map { value -> Double in
                    let v = min(1, max(0, value))
                    return v <= 0.0031308 ? 12.92*v : 1.055*pow(v, 1/2.4) - 0.055
                }
                return Color(.sRGB, red: s[0], green: s[1], blue: s[2])
            }
            fit.a *= 0.94
            fit.b *= 0.94
        }
    }
}

/// The colours the panel takes from a cover.
struct Palette: Equatable {
    var accent = Color(red: 0.87, green: 0.85, blue: 0.80)
    var onAccent = Color.black.opacity(0.82)
    var dark = true

    /// Panel glass carries a wash of the accent, so the surfaces stay the cover's colour instead of going grey.
    var glass: Glass { .regular.tint(accent.opacity(0.18)) }

    init() {}

    init(samples: [Lab]) {
        let n = Double(samples.count)
        let mean = Lab(l: samples.reduce(0) { $0 + $1.l }/n, a: samples.reduce(0) { $0 + $1.a }/n,
                       b: samples.reduce(0) { $0 + $1.b }/n)
        dark = mean.l < 0.5

        // Group the cover into six colours: seed with the average, then keep adding
        // whichever sample is least like the seeds so far, and settle with k-means.
        var centers = [mean]
        func nearest(_ p: Lab) -> (index: Int, distance: Double) {
            var best = (index: 0, distance: Double.infinity)
            for (i, c) in centers.enumerated() {
                let d = p.distance(to: c)
                if d < best.distance { best = (i, d) }
            }
            return best
        }
        while centers.count < 6 {
            let farthest = samples.max { nearest($0).distance < nearest($1).distance } ?? mean
            centers.append(farthest)
        }
        var shares = [Double](repeating: 0, count: centers.count)
        for _ in 0..<10 {
            var sums = [Lab](repeating: Lab(), count: centers.count)
            var counts = [Double](repeating: 0, count: centers.count)
            for p in samples {
                let i = nearest(p).index
                sums[i].l += p.l; sums[i].a += p.a; sums[i].b += p.b
                counts[i] += 1
            }
            for i in centers.indices where counts[i] > 0 {
                centers[i] = Lab(l: sums[i].l/counts[i], a: sums[i].a/counts[i], b: sums[i].b/counts[i])
            }
            shares = counts.map { $0/n }
        }

        // The accent is the cover's most colourful sizeable region, not merely its most common colour.
        func appeal(_ i: Int) -> Double {
            centers[i].chroma * pow(shares[i], 0.35) * max(0.25, 1 - abs(centers[i].l - 0.65)*1.5)
        }
        var pick = centers.indices.filter { shares[$0] > 0.02 }.max { appeal($0) < appeal($1) }.map { centers[$0] } ?? mean
        if pick.chroma < 0.035 {
            // A black-and-white cover gets neutral controls instead of an invented colour.
            pick.l = dark ? 0.92 : 0.28
        } else {
            // Keep the cover's hue and chroma; only move lightness far enough to read on the glass.
            pick.l = dark ? min(0.86, max(0.70, pick.l)) : min(0.60, max(0.44, pick.l))
        }
        accent = pick.color
        onAccent = pick.l > 0.66 ? Color.black.opacity(0.82) : .white
    }
}

/// A cover, decoded once into everything the panel draws from it.
struct Artwork: @unchecked Sendable {
    let id = UUID()
    let image: NSImage
    /// The cover blurred into a colour field that sits behind the glass.
    let backdrop: NSImage
    let palette: Palette

    private static let renderer = CIContext(options: [.useSoftwareRenderer: true])

    init?(data: Data) {
        guard let image = NSImage(data: data),
              let cover = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let swatch = cover.resampled(to: 32), let field = cover.resampled(to: 64)?.makeImage(),
              let pixels = swatch.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        let samples = stride(from: 0, to: 32*32*4, by: 4).map {
            Lab(red: Double(pixels[$0])/255, green: Double(pixels[$0+1])/255, blue: Double(pixels[$0+2])/255)
        }
        let frame = CGRect(x: 0, y: 0, width: 64, height: 64)
        // Averaging greys colours out, so a little saturation goes back in after the blur.
        let blurred = CIImage(cgImage: field).clampedToExtent().applyingGaussianBlur(sigma: 7)
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.4]).cropped(to: frame)
        guard let soft = Artwork.renderer.createCGImage(blurred, from: frame) else { return nil }
        self.image = image
        backdrop = NSImage(cgImage: soft, size: frame.size)
        palette = Palette(samples: samples)
    }
}

extension CGImage {
    func resampled(to side: Int) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side*4,
                                      space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.draw(self, in: CGRect(x: 0, y: 0, width: side, height: side))
        return context
    }
}

@MainActor
final class Player: ObservableObject {
    @Published var track = Track()
    @Published var artwork: Artwork?
    @Published var draftVolume: Double?
    /// Where the scrubber is being held, in seconds, while it is held.
    @Published var draftPosition: Double?
    var art: NSImage? { artwork?.image }
    var palette: Palette { artwork?.palette ?? Palette() }
    var onChange: (() -> Void)?
    private var loading: Task<Void, Never>?
    private var busy = false
    private var pending = [[String]]()
    private var angle = 0.0
    private var start = Date()
    func rotation(_ date: Date) -> Double {
        angle + (track.playing ? date.timeIntervalSince(start)*90 : 0)
    }

    func send(_ args: String...) {
        if busy {
            if args.first != "read" { pending.append(args) }
            return
        }
        run(args)
    }

    private func run(_ args: [String]) {
        busy = true
        let script = Bundle.main.path(forResource: "spotify", ofType: "applescript")!
        DispatchQueue.global().async {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = [script] + args
            process.standardOutput = pipe
            process.standardError = pipe
            var output = ""
            do {
                try process.run()
                output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                process.waitUntilExit()
            } catch { output = error.localizedDescription }
            let result = Track.parse(output)
            DispatchQueue.main.async {
                self.update(result)
                self.busy = false
                if !self.pending.isEmpty { self.run(self.pending.removeFirst()) }
            }
        }
    }

    private var settle: DispatchWorkItem?

    /// Turns the volume by `delta`. The knob moves at once; Spotify is told when the gesture ends, or a
    /// moment after the last scroll, so a drag doesn't queue a command for every point it moves.
    func turnVolume(by delta: Double, done: Bool) {
        settle?.cancel()
        if delta != 0 { draftVolume = min(100, max(0, (draftVolume ?? track.volume) + delta)) }
        let commit = DispatchWorkItem { [weak self] in
            guard let self, let volume = self.draftVolume else { return }
            self.track.volume = volume
            self.draftVolume = nil
            self.send("volume", String(Int(volume.rounded())))
        }
        settle = commit
        DispatchQueue.main.asyncAfter(deadline: .now() + (done ? 0 : 0.3), execute: commit)
    }

    /// Follows the pointer round the platter's rim while the scrubber is held. `turn` is how far
    /// round the pointer is, from 0 at the top to 1 back at the top.
    func scrub(to turn: Double) {
        guard track.duration > 0 else { return }
        var fraction = turn
        if let held = draftPosition {
            // Dragged over the top, the scrubber stops at the end of the song it was nearer instead of jumping to the other.
            let before = held/track.duration
            if abs(turn - before) > 0.5 { fraction = before > 0.5 ? 1 : 0 }
        }
        draftPosition = fraction*track.duration
    }

    /// Lets go of the scrubber and moves Spotify to where it was left.
    func endScrub() {
        guard let held = draftPosition else { return }
        // A second short of the end, so letting go there doesn't skip to the next song.
        let position = min(max(0, held), max(0, track.duration - 1))
        track.position = position
        draftPosition = nil
        send("seek", String(Int(position)))
    }

    private func update(_ result: Track) {
        var next = result
        // A reading taken before a waiting change would move the knob or the scrubber back for a moment.
        if pending.contains(where: { $0.first == "volume" }) { next.volume = track.volume }
        if pending.contains(where: { $0.first == "seek" }) { next.position = track.position }
        let changed = track.cover != next.cover
        let now = Date()
        angle = rotation(now).truncatingRemainder(dividingBy: 360)
        start = now
        let playbackChanged = track.playing != next.playing
        track = next
        defer { if changed || playbackChanged { onChange?() } }
        guard changed else { return }
        loading?.cancel()
        guard let url = URL(string: next.cover), url.scheme == "https" else {
            artwork = nil
            return
        }
        // The previous cover stays up until the next one is ready, so the panel cross-fades between them.
        loading = Task {
            for delay in [0, 2, 10] {
                try? await Task.sleep(nanoseconds: UInt64(delay)*1_000_000_000)
                guard !Task.isCancelled else { return }
                let loaded: Artwork? = await Task.detached {
                    guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
                    return Artwork(data: data)
                }.value
                guard !Task.isCancelled else { return }
                artwork = loaded
                onChange?()
                if loaded != nil { return }
            }
        }
    }
}

/// A 12-inch record from above: satin bands of groove broken by glossy gaps between tracks, a smooth
/// lead-in at the rim and run-out by the label, and light that stays put while the label turns.
struct Vinyl: View {
    @ObservedObject var player: Player
    /// Where one track ends and the next begins, as radii on the 132-point disc.
    static let gaps: [Double] = [73.5, 85.5, 98, 108.5, 119.5]

    /// Two opposite streaks of light, as stops round a circle with the streaks at a quarter and three quarters.
    static func streaks(_ color: Color, peaks: (Double, Double), halfWidth: Double) -> Gradient {
        let profile: [(Double, Double)] = [(-1, 0), (-0.6, 0.12), (-0.32, 0.42), (-0.12, 0.84), (0, 1), (0.12, 0.84), (0.32, 0.42), (0.6, 0.12), (1, 0)]
        var stops = [Gradient.Stop(color: color.opacity(0), location: 0)]
        for (centre, peak) in [(0.25, peaks.0), (0.75, peaks.1)] {
            stops += profile.map { Gradient.Stop(color: color.opacity(peak*$0.1), location: centre + $0.0*halfWidth) }
        }
        return Gradient(stops: stops + [Gradient.Stop(color: color.opacity(0), location: 1)])
    }

    var body: some View {
        let accent = player.palette.accent
        ZStack {
            Canvas { ctx, size in
                let edge = size.width/2
                ctx.translateBy(x: edge, y: edge)
                func ring(_ r: Double) -> Path { Path(ellipseIn: CGRect(x: -r, y: -r, width: 2*r, height: 2*r)) }
                func noise(_ r: Double) -> Double { 0.5 + 0.26*sin(r*0.83 + 1.3) + 0.15*sin(r*2.31 + 0.4) + 0.09*sin(r*4.9 + 2.2) }
                let inner = 59.5, outer = 128.0
                let grooved = Path { $0.addPath(ring(outer)); $0.addPath(ring(inner)) }
                let light = Vinyl.streaks(.white, peaks: (0.50, 0.58), halfWidth: 0.115)
                let gloss = Vinyl.streaks(.white, peaks: (0.34, 0.40), halfWidth: 0.115)
                let second = Vinyl.streaks(.white, peaks: (0.16, 0.12), halfWidth: 0.05)
                // The record picks up a little of the cover's colour from the glass around it.
                let sheen = Vinyl.streaks(accent, peaks: (0.13, 0.10), halfWidth: 0.16)

                ctx.fill(ring(edge), with: .color(Color(white: 0.028)))
                // Grooves scatter light, so the playing surface is a shade lighter than smooth vinyl.
                ctx.fill(grooved, with: .color(.white.opacity(0.05)), style: FillStyle(eoFill: true))
                ctx.fill(ring(edge), with: .conicGradient(sheen, center: .zero, angle: .degrees(315)))
                ctx.fill(ring(edge), with: .conicGradient(second, center: .zero, angle: .degrees(160)))
                ctx.fill(ring(edge), with: .conicGradient(light, center: .zero, angle: .degrees(225)))

                // Loud and quiet passages pack the groove differently, which shows as bands across the light.
                let bands = Gradient(stops: (0...60).map {
                    let t = Double($0)/60
                    return Gradient.Stop(color: .black.opacity(0.06 + 0.34*noise(inner + t*(outer - inner))), location: t)
                })
                ctx.fill(grooved, with: .radialGradient(bands, center: .zero, startRadius: inner, endRadius: outer), style: FillStyle(eoFill: true))
                var r = inner + 0.8, i = 0.0
                while r < outer - 0.3 {
                    if !Vinyl.gaps.contains(where: { abs($0 - r) < 1.05 }) {
                        let grain = (sin(i*12.9898)*43758.5453).truncatingRemainder(dividingBy: 1).magnitude
                        ctx.stroke(ring(r), with: .color(.black.opacity(0.24 + 0.4*grain)), lineWidth: 0.4 + 0.2*grain)
                    }
                    r += 0.97; i += 1
                }
                // Between tracks the vinyl is smooth: black out of the light, brighter than the groove in it.
                for gap in Vinyl.gaps {
                    ctx.stroke(ring(gap), with: .color(.black.opacity(0.8)), lineWidth: 1.5)
                    ctx.stroke(ring(gap), with: .conicGradient(gloss, center: .zero, angle: .degrees(225)), lineWidth: 1.5)
                }

                // Run-out: smooth and glossy, with the spiral's last turn and the locked groove.
                let runout = Path { $0.addPath(ring(inner)); $0.addPath(ring(46)) }
                ctx.fill(runout, with: .color(.black.opacity(0.42)), style: FillStyle(eoFill: true))
                ctx.stroke(ring(inner), with: .color(.black.opacity(0.7)), lineWidth: 0.7)
                ctx.stroke(ring(56.4), with: .color(.black.opacity(0.55)), lineWidth: 0.5)
                ctx.stroke(ring(51.6), with: .color(.black.opacity(0.75)), lineWidth: 0.8)
                ctx.stroke(ring(50.7), with: .color(.white.opacity(0.07)), lineWidth: 0.4)

                // The rim is a raised bead that catches a thin line of light.
                ctx.stroke(ring(outer + 0.2), with: .color(.black.opacity(0.6)), lineWidth: 0.6)
                ctx.stroke(ring(edge - 1.7), with: .color(.white.opacity(0.09)), lineWidth: 0.8)
                ctx.stroke(ring(edge - 0.6), with: .color(.black.opacity(0.9)), lineWidth: 1.2)
            }
            TimelineView(.animation(minimumInterval: 1/30, paused: !player.track.playing)) { time in
                ZStack {
                    Circle().fill(Color(white: 0.84))
                    if let art = player.art {
                        Image(nsImage: art).resizable().scaledToFill()
                    } else {
                        Text("SPOTIBAR").font(.system(size: 10, weight: .black)).tracking(1).offset(y: -19)
                        Text("33 ⅓ RPM").font(.system(size: 8, design: .monospaced)).offset(y: 18)
                    }
                }.foregroundStyle(Color(white: 0.1)).frame(width: 92,height: 92).clipShape(Circle())
                    .rotationEffect(.degrees(player.rotation(time.date)))
            }
            // The label is paper pressed into the vinyl: a soft sheen, the ring the press leaves, and
            // the deck's spindle through the hole. None of it turns with the record.
            Canvas { ctx, size in
                ctx.translateBy(x: size.width/2, y: size.height/2)
                func ring(_ r: Double) -> Path { Path(ellipseIn: CGRect(x: -r, y: -r, width: 2*r, height: 2*r)) }
                ctx.fill(ring(46), with: .linearGradient(Gradient(colors: [.white.opacity(0.20), .clear, .black.opacity(0.20)]),
                                                         startPoint: CGPoint(x: -30, y: -36), endPoint: CGPoint(x: 30, y: 36)))
                ctx.stroke(ring(45.6), with: .color(.black.opacity(0.5)), lineWidth: 0.9)
                ctx.stroke(ring(14.6), with: .color(.black.opacity(0.14)), lineWidth: 0.6)
                ctx.stroke(ring(15.2), with: .color(.white.opacity(0.13)), lineWidth: 0.5)
                ctx.fill(ring(5), with: .color(.black.opacity(0.55)))
                ctx.fill(ring(3.6), with: .radialGradient(Gradient(colors: [Color(white: 1), Color(white: 0.74), Color(white: 0.3)]),
                                                          center: CGPoint(x: -1.1, y: -1.3), startRadius: 0, endRadius: 4.6))
                ctx.stroke(ring(3.6), with: .color(.black.opacity(0.75)), lineWidth: 0.5)
            }
        }.frame(width: 264,height: 264)
        // A hairline of light keeps the disc's edge readable against the platter.
        .overlay(Circle().strokeBorder(.white.opacity(0.10), lineWidth: 1))
    }
}

/// A pivoted tonearm seen from above, with the proportions of a real deck: the stylus sits a little
/// further from the pivot than the spindle does, and the headshell is canted so the cartridge rides
/// tangent to the groove.
struct Tonearm: View {
    let playing: Bool
    let progress: Double
    /// While the scrubber is held the arm keeps up with the hand instead of gliding.
    let scrubbing: Bool
    /// The cartridge body takes the cover's accent.
    let tint: Color

    /// The pivot, measured from the record's spindle.
    static let mount = CGSize(width: 118, height: -132)
    /// Pivot to stylus.
    static let length = 190.0
    /// The pivot's place inside this view's frame.
    static let hub = CGPoint(x: 20, y: 38)
    static let frame = CGSize(width: 60, height: 242)
    /// Degrees of swing when the arm is parked on its rest, clear of the record.
    static let parked = -4.5
    static let cant = 23.0

    /// The tube's centre line from the pivot to the headshell collar, as a cubic.
    static let tube: [CGPoint] = {
        let forward = CGPoint(x: -sin(cant * .pi/180), y: cos(cant * .pi/180))
        let collar = CGPoint(x: -30*forward.x, y: length - 30*forward.y)
        return [.zero, CGPoint(x: 0, y: 70), CGPoint(x: collar.x - 46*forward.x, y: collar.y - 46*forward.y), collar]
    }()

    static func tubePoint(_ t: Double) -> (point: CGPoint, tangent: CGPoint) {
        let p = tube, u = 1 - t
        func mix(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double { u*u*u*a + 3*u*u*t*b + 3*u*t*t*c + t*t*t*d }
        func slope(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double { 3*(u*u*(b - a) + 2*u*t*(c - b) + t*t*(d - c)) }
        return (CGPoint(x: mix(p[0].x, p[1].x, p[2].x, p[3].x), y: mix(p[0].y, p[1].y, p[2].y, p[3].y)),
                CGPoint(x: slope(p[0].x, p[1].x, p[2].x, p[3].x), y: slope(p[0].y, p[1].y, p[2].y, p[3].y)))
    }

    /// Degrees the arm has swung from pointing straight down the view.
    private var angle: Double {
        guard playing else { return Tonearm.parked }
        // The stylus moves on an arc about the pivot. Find where that arc crosses the groove for this
        // moment in the song: the outermost groove at the start, the innermost at the end.
        let radius = 125 - 60 * min(1, max(0, progress))
        let reach = hypot(Tonearm.mount.width, Tonearm.mount.height)
        let bearing = atan2(-Tonearm.mount.height, -Tonearm.mount.width)
        let swing = acos((reach*reach + Tonearm.length*Tonearm.length - radius*radius)/(2*reach*Tonearm.length))
        return (bearing - swing) * 180 / .pi - 90
    }

    var body: some View {
        Canvas { ctx, _ in
            ctx.translateBy(x: Tonearm.hub.x, y: Tonearm.hub.y)
            func metal(_ whites: [Double], from a: Double, to b: Double) -> GraphicsContext.Shading {
                .linearGradient(Gradient(colors: whites.map { Color(white: $0) }), startPoint: CGPoint(x: a, y: 0), endPoint: CGPoint(x: b, y: 0))
            }
            func line(_ x1: Double, _ y1: Double, _ x2: Double, _ y2: Double) -> Path {
                Path { $0.move(to: CGPoint(x: x1, y: y1)); $0.addLine(to: CGPoint(x: x2, y: y2)) }
            }

            // Counterweight on its stub, behind the pivot.
            ctx.fill(Path(CGRect(x: -2.3, y: -14, width: 4.6, height: 14)), with: metal([0.3, 0.85, 0.4], from: -2.3, to: 2.3))
            ctx.fill(Path(roundedRect: CGRect(x: -8.5, y: -32, width: 17, height: 19), cornerRadius: 2.6),
                     with: metal([0.05, 0.24, 0.6, 0.26, 0.06], from: -8.5, to: 8.5))
            for y in stride(from: -28.6, through: -18, by: 3.5) {
                ctx.stroke(line(-8, y, 8, y), with: .color(.black.opacity(0.4)), lineWidth: 0.6)
            }
            ctx.fill(Path(roundedRect: CGRect(x: -8.5, y: -14.6, width: 17, height: 2.6), cornerRadius: 1), with: metal([0.35, 0.92, 0.45], from: -8.5, to: 8.5))

            // The tube.
            let t = Tonearm.tube
            let tube = Path { $0.move(to: t[0]); $0.addCurve(to: t[3], control1: t[1], control2: t[2]) }
            ctx.stroke(tube, with: .color(Color(white: 0.11)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            ctx.stroke(tube, with: .color(Color(white: 0.6)), style: StrokeStyle(lineWidth: 3.8, lineCap: .round))
            ctx.stroke(tube.offsetBy(dx: -0.8, dy: 0), with: .color(Color(white: 0.97)), style: StrokeStyle(lineWidth: 1.3, lineCap: .round))

            // The headshell, drawn in its own frame: origin at the stylus, +y the way the groove runs.
            var head = ctx
            head.translateBy(x: 0, y: Tonearm.length)
            head.rotate(by: .degrees(Tonearm.cant))
            let lift = Path {
                $0.move(to: CGPoint(x: 4, y: -8))
                $0.addLine(to: CGPoint(x: 15, y: -8))
                $0.addQuadCurve(to: CGPoint(x: 19, y: -3), control: CGPoint(x: 19, y: -8))
            }
            head.stroke(lift, with: .color(Color(white: 0.1)), style: StrokeStyle(lineWidth: 3.2, lineCap: .round, lineJoin: .round))
            head.stroke(lift, with: .color(Color(white: 0.84)), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            // The cartridge shows as a nose under the front of the shell, with the white index line
            // real cartridges carry to mark where the stylus sits.
            let nose = Path {
                $0.move(to: CGPoint(x: -5.2, y: -6)); $0.addLine(to: CGPoint(x: 5.2, y: -6))
                $0.addLine(to: CGPoint(x: 4, y: 3.2)); $0.addLine(to: CGPoint(x: -4, y: 3.2)); $0.closeSubpath()
            }
            head.fill(nose, with: .color(tint))
            head.fill(nose, with: .linearGradient(Gradient(colors: [.white.opacity(0.28), .clear, .black.opacity(0.38)]),
                                                  startPoint: CGPoint(x: -5, y: 0), endPoint: CGPoint(x: 5, y: 0)))
            head.stroke(nose, with: .color(.black.opacity(0.6)), style: StrokeStyle(lineWidth: 0.6, lineJoin: .round))
            head.stroke(line(0, -1, 0, 3.2), with: .color(.white.opacity(0.95)), lineWidth: 1)
            let shell = Path {
                $0.move(to: CGPoint(x: -2.8, y: -30)); $0.addLine(to: CGPoint(x: 2.8, y: -30))
                $0.addLine(to: CGPoint(x: 6.6, y: -19)); $0.addLine(to: CGPoint(x: 6.6, y: -3))
                $0.addLine(to: CGPoint(x: -6.6, y: -3)); $0.addLine(to: CGPoint(x: -6.6, y: -19)); $0.closeSubpath()
            }
            head.fill(shell, with: metal([0.5, 0.93, 0.74, 0.56], from: -6.6, to: 6.6))
            head.stroke(shell, with: .color(Color(white: 0.08)), style: StrokeStyle(lineWidth: 0.7, lineJoin: .round))
            for x in [-3.3, 3.3] {
                head.fill(Path(roundedRect: CGRect(x: x - 0.8, y: -17.5, width: 1.6, height: 11), cornerRadius: 0.8), with: .color(Color(white: 0.1)))
                let screw = Path(ellipseIn: CGRect(x: x - 1.9, y: -13.9, width: 3.8, height: 3.8))
                head.fill(screw, with: .color(Color(white: 0.92)))
                head.stroke(screw, with: .color(Color(white: 0.15)), lineWidth: 0.5)
                head.stroke(line(x - 1.2, -12.6, x + 1.2, -11.4), with: .color(Color(white: 0.25)), lineWidth: 0.6)
            }
            head.fill(Path(roundedRect: CGRect(x: -3.7, y: -34.5, width: 7.4, height: 6), cornerRadius: 1.3), with: metal([0.16, 0.7, 0.3, 0.14], from: -3.7, to: 3.7))

            // Bearing housing and pivot cap.
            let yoke = Path(roundedRect: CGRect(x: -7.5, y: -6.5, width: 15, height: 13), cornerRadius: 3.2)
            ctx.fill(yoke, with: metal([0.42, 0.9, 0.66, 0.4], from: -7.5, to: 7.5))
            ctx.stroke(yoke, with: .color(Color(white: 0.08)), lineWidth: 0.7)
            ctx.fill(Path(ellipseIn: CGRect(x: -4, y: -4, width: 8, height: 8)),
                     with: .radialGradient(Gradient(colors: [Color(white: 0.4), Color(white: 0.04)]), center: CGPoint(x: -1.2, y: -1.5), startRadius: 0, endRadius: 5.2))
            ctx.fill(Path(ellipseIn: CGRect(x: -2.3, y: -2.6, width: 1.7, height: 1.7)), with: .color(.white.opacity(0.75)))
        }.frame(width: Tonearm.frame.width, height: Tonearm.frame.height)
        .rotationEffect(.degrees(angle), anchor: UnitPoint(x: Tonearm.hub.x/Tonearm.frame.width, y: Tonearm.hub.y/Tonearm.frame.height))
        .animation(scrubbing ? .easeOut(duration: 0.1) : .linear(duration: 1.45), value: progress)
        .animation(.easeInOut(duration: 0.68).delay(playing ? 0 : 0.14), value: playing)
        // Lifted off the record, the arm throws a longer, softer shadow.
        .shadow(color: .black.opacity(0.4),radius: playing ? 1.2 : 4,x: 2,y: playing ? 2 : 7)
        .animation(.easeInOut(duration: 0.16).delay(playing ? 0.68 : 0), value: playing)
        .allowsHitTesting(false)
    }
}

/// The parts of the tonearm that stay put: the plate under the pivot and the rest the arm parks on.
struct TonearmBase: View {
    var body: some View {
        Canvas { ctx, _ in
            ctx.translateBy(x: Tonearm.hub.x, y: Tonearm.hub.y)
            var plate = ctx
            plate.addFilter(.shadow(color: .black.opacity(0.45), radius: 3, x: 1, y: 2))
            plate.fill(Path(ellipseIn: CGRect(x: -16, y: -16, width: 32, height: 32)),
                       with: .linearGradient(Gradient(colors: [Color(white: 0.36), Color(white: 0.09)]), startPoint: CGPoint(x: -8, y: -16), endPoint: CGPoint(x: 8, y: 16)))
            ctx.stroke(Path(ellipseIn: CGRect(x: -15.5, y: -15.5, width: 31, height: 31)), with: .color(.white.opacity(0.24)), lineWidth: 0.8)
            ctx.stroke(Path(ellipseIn: CGRect(x: -11.5, y: -11.5, width: 23, height: 23)), with: .color(.black.opacity(0.55)), lineWidth: 0.8)

            // The rest sits under the tube where the parked arm crosses it, turned to cradle it.
            let cradle = Tonearm.tubePoint(0.55)
            var rest = ctx
            rest.rotate(by: .degrees(Tonearm.parked))
            rest.translateBy(x: cradle.point.x, y: cradle.point.y)
            rest.rotate(by: .radians(atan2(cradle.tangent.y, cradle.tangent.x) - .pi/2))
            var post = rest
            post.addFilter(.shadow(color: .black.opacity(0.45), radius: 2.5, x: 1, y: 2))
            post.fill(Path(roundedRect: CGRect(x: -7.5, y: -5.5, width: 15, height: 11), cornerRadius: 3.2),
                      with: .linearGradient(Gradient(colors: [Color(white: 0.34), Color(white: 0.1)]), startPoint: CGPoint(x: 0, y: -5.5), endPoint: CGPoint(x: 0, y: 5.5)))
            for x in [-5.4, 5.4] {
                rest.fill(Path(roundedRect: CGRect(x: x - 1.3, y: -5.5, width: 2.6, height: 11), cornerRadius: 1.2), with: .color(Color(white: 0.62)))
            }
        }.frame(width: Tonearm.frame.width, height: Tonearm.frame.height).allowsHitTesting(false)
    }
}

/// The cover as a soft field of its own colours, behind everything.
struct Backdrop: View {
    let artwork: Artwork?
    let dark: Bool
    var body: some View {
        GeometryReader { geo in
            ZStack {
                LinearGradient(colors: [Color(red: 0.21, green: 0.22, blue: 0.26), Color(red: 0.08, green: 0.085, blue: 0.11)],
                               startPoint: .top, endPoint: .bottom)
                if let artwork {
                    Image(nsImage: artwork.backdrop).resizable().interpolation(.high).scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height).clipped()
                        .id(artwork.id).transition(.opacity)
                }
                dark ? Color.black.opacity(0.08) : Color.white.opacity(0.04)
            }
        }
    }
}

/// A knurled metal volume knob inside a gauge of the cover's accent. Drag up or to the right to
/// turn it up, or scroll over it.
struct Knob: View {
    @ObservedObject var player: Player
    let tint: Color

    var body: some View {
        let volume = player.draftVolume ?? player.track.volume, level = min(1, max(0, volume/100))
        ZStack {
            Circle().trim(from: 0, to: 0.75)
                .stroke(.primary.opacity(0.18), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(135))
            Circle().trim(from: 0, to: 0.75*level)
                .stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(135))
            Canvas { ctx, size in
                let r = size.width/2
                ctx.translateBy(x: r, y: r)
                func disc(_ r: Double) -> Path { Path(ellipseIn: CGRect(x: -r, y: -r, width: 2*r, height: 2*r)) }
                ctx.fill(disc(r), with: .linearGradient(Gradient(colors: [Color(white: 0.44), Color(white: 0.05)]),
                                                        startPoint: CGPoint(x: -r*0.6, y: -r), endPoint: CGPoint(x: r*0.6, y: r)))
                for i in 0..<40 {
                    let a = Double(i)/40 * 2 * .pi
                    let notch = Path {
                        $0.move(to: CGPoint(x: cos(a)*(r - 0.5), y: sin(a)*(r - 0.5)))
                        $0.addLine(to: CGPoint(x: cos(a)*(r - 3.4), y: sin(a)*(r - 3.4)))
                    }
                    ctx.stroke(notch, with: .color(.black.opacity(0.55)), lineWidth: 0.8)
                }
                // The brushed cap's highlights stay where the light is; only the pointer turns.
                let whites: [Double] = [0.96, 0.56, 0.9, 0.5, 0.96, 0.56, 0.9, 0.5, 0.96]
                ctx.fill(disc(r - 4.2), with: .conicGradient(Gradient(colors: whites.map { Color(white: $0) }), center: .zero, angle: .degrees(-50)))
                ctx.stroke(disc(r - 4.2), with: .color(.black.opacity(0.6)), lineWidth: 0.7)
            }.frame(width: 36,height: 36).shadow(color: .black.opacity(0.4),radius: 2.5,x: 1,y: 2)
            Capsule().fill(Color(white: 0.08)).frame(width: 2.5,height: 8).offset(y: -8)
                .rotationEffect(.degrees(-135 + 270*level))
            Image(systemName: level > 0 ? "speaker.wave.2.fill" : "speaker.slash.fill").font(.system(size: 7.5, weight: .semibold))
                .foregroundStyle(.secondary).offset(y: 22)
        }.frame(width: 52,height: 52)
        // A change that comes from Spotify eases in; one from the hand follows it exactly.
        .animation(player.draftVolume == nil ? .easeOut(duration: 0.2) : nil, value: level)
        .overlay { KnobInput { player.turnVolume(by: $0, done: $1) } }
        .accessibilityElement().accessibilityLabel("Volume").accessibilityValue("\(Int(volume.rounded())) percent")
        .accessibilityAdjustableAction { player.turnVolume(by: $0 == .increment ? 5 : -5, done: true) }
    }
}

/// The knob's mouse handling, in AppKit because SwiftUI has no gesture for the scroll wheel.
struct KnobInput: NSViewRepresentable {
    /// Called with a change in volume, and whether the gesture is over.
    let turn: (Double, Bool) -> Void

    func makeNSView(context: Context) -> Surface {
        let view = Surface()
        view.toolTip = "Volume"
        return view
    }
    func updateNSView(_ view: Surface, context: Context) { view.turn = turn }

    final class Surface: NSView {
        var turn: (Double, Bool) -> Void = { _, _ in }
        override func mouseDown(with event: NSEvent) {}
        override func mouseDragged(with event: NSEvent) { turn((event.deltaX - event.deltaY)*0.8, false) }
        override func mouseUp(with event: NSEvent) { turn(0, true) }
        override func scrollWheel(with event: NSEvent) {
            // Up means louder for the hand, whichever way the system is set to scroll.
            let up = event.isDirectionInvertedFromDevice ? -event.scrollingDeltaY : event.scrollingDeltaY
            turn(up*(event.hasPreciseScrollingDeltas ? 0.15 : 2), false)
        }
    }
}

/// The whole panel is one turntable on a plinth of glass: the song where a deck carries its badge,
/// the scrubber round the platter's rim, the transport and the volume along the front edge.
struct Panel: View {
    @ObservedObject var player: Player

    static let plinth = CGSize(width: 264, height: 352)
    /// The backdrop left showing round the plinth.
    static let margin = 10.0
    /// The deck's parts are drawn at their full size, then the deck as a whole is scaled to the plinth.
    static let scale = 0.82
    /// The record's spindle on the plinth. The platter sits left of centre, as on a real deck, to leave the arm room.
    static let spindle = CGPoint(x: 126, y: 162)

    var body: some View {
        let song = player.track, look = player.palette, size = Panel.plinth
        let position = player.draftPosition ?? song.position
        ZStack(alignment: .topLeading) {
            deck(song, look)
            if song.connected, song.duration > 0 { scrubber(song, position) }
            VStack(alignment: .leading, spacing: 1) {
                Text(song.title).font(.system(size: 15, weight: .bold)).lineLimit(1)
                if song.connected {
                    Text(song.artist).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                }
            }.frame(width: 190, alignment: .leading).offset(x: 16,y: 11)
            if song.connected {
                Text("\(clock(position)) / \(clock(song.duration))")
                    .font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
                    .offset(x: 16,y: 263).allowsHitTesting(false)
                controls(song, look).offset(x: 16,y: 288)
            } else {
                // With nothing to control, the front edge says what is needed instead.
                Text(song.artist).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
                    .frame(width: size.width - 32,height: 52, alignment: .leading).offset(x: 16,y: 288)
            }
            Menu {
                Button("Open Spotify") { NSWorkspace.shared.open(URL(fileURLWithPath: "/Applications/Spotify.app")) }
                Button("Quit SpotiBar") { NSApp.terminate(nil) }
            } label: { Image(systemName: "ellipsis").font(.system(size: 13, weight: .semibold)).frame(width: 26,height: 20) }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().offset(x: size.width - 31,y: 262)
        }.frame(width: size.width,height: size.height, alignment: .topLeading)
        // The plinth's corners follow the popover's own, so the margin is the same width all the way
        // round. The minimum stands in if the popover doesn't say what its corner is.
        .glassEffect(look.glass, in: ConcentricRectangle(corners: .concentric(minimum: 12), isUniform: true))
        .buttonStyle(.plain).padding(Panel.margin)
        .background { Backdrop(artwork: player.artwork, dark: look.dark) }
        .environment(\.colorScheme, look.dark ? .dark : .light)
        .preferredColorScheme(look.dark ? .dark : .light)
        .animation(.easeInOut(duration: 0.6), value: player.artwork?.id)
    }

    private func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        return String(format: "%d:%02d", s/60, s%60)
    }

    /// The rim is the scrubber's handle as well: press on it and drag round the platter to move
    /// through the song. The band that takes the press is wider than the rim, to be easy to catch.
    private func scrubber(_ song: Track, _ position: Double) -> some View {
        let reach = 122.0
        return Color.clear.frame(width: 2*reach,height: 2*reach)
            .contentShape(Circle().inset(by: 12).stroke(lineWidth: 24))
            .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                let turn = atan2(drag.location.x - reach, reach - drag.location.y)/(2 * .pi)
                player.scrub(to: turn < 0 ? turn + 1 : turn)
            }.onEnded { _ in player.endScrub() })
            .pointerStyle(.link)
            .accessibilityElement().accessibilityLabel("Position")
            .accessibilityValue("\(clock(position)) of \(clock(song.duration))")
            .accessibilityAdjustableAction {
                player.draftPosition = position + ($0 == .increment ? 10 : -10)
                player.endScrub()
            }
            .position(Panel.spindle)
    }

    /// The platter, the record and the arm.
    private func deck(_ song: Track, _ look: Palette) -> some View {
        let scale = Panel.scale, size = Panel.plinth
        let spindle = CGPoint(x: Panel.spindle.x/scale, y: Panel.spindle.y/scale)
        let arm = CGSize(width: spindle.x + Tonearm.mount.width - Tonearm.hub.x, height: spindle.y + Tonearm.mount.height - Tonearm.hub.y)
        let scrubbing = player.draftPosition != nil
        let progress = song.duration > 0 ? min(1, max(0, (player.draftPosition ?? song.position)/song.duration)) : 0
        return ZStack(alignment: .topLeading) {
            Ellipse().fill(look.accent.opacity(0.55)).frame(width: 236,height: 24)
                .blur(radius: 16).position(x: spindle.x,y: spindle.y + 128)
            // The platter shows as a rim round the record, and the rim is the scrubber: it fills
            // clockwise from the top as the song plays, and thickens while it is held.
            ZStack {
                Circle().fill(LinearGradient(colors: [Color(white: 0.32), Color(white: 0.09)], startPoint: .topLeading, endPoint: .bottomTrailing))
                Circle().strokeBorder(.white.opacity(0.18), lineWidth: 1)
                Circle().trim(from: 0, to: progress)
                    .stroke(look.accent, style: StrokeStyle(lineWidth: scrubbing ? 5.6 : 3.4, lineCap: .round))
                    .rotationEffect(.degrees(-90)).padding(3.6)
                    .animation(scrubbing ? nil : .linear(duration: 1.45), value: progress)
                    .animation(.easeOut(duration: 0.15), value: scrubbing)
            }.frame(width: 278,height: 278).shadow(color: .black.opacity(0.35),radius: 9,y: 7).position(spindle)
            Vinyl(player: player).position(spindle)
            TonearmBase().offset(arm)
            Tonearm(playing: song.playing, progress: progress, scrubbing: scrubbing, tint: look.accent).offset(arm)
        }.frame(width: size.width/scale,height: size.height/scale, alignment: .topLeading)
        .scaleEffect(scale, anchor: .topLeading)
        .frame(width: size.width,height: size.height, alignment: .topLeading)
        .allowsHitTesting(false)
    }

    /// The front edge: transport where a deck has its start button, volume where it has its pitch control.
    private func controls(_ song: Track, _ look: Palette) -> some View {
        HStack(spacing: 0) {
            GlassEffectContainer(spacing: 6) {
                HStack(spacing: 8) {
                    Button { player.send("previous") } label: {
                        Image(systemName: "backward.fill").frame(width: 40,height: 40).contentShape(Circle())
                    }.glassEffect(.regular.interactive(), in: Circle())
                    // A puck of the cover's accent, seated in a glass bezel.
                    Button { player.send("toggle") } label: {
                        Image(systemName: song.playing ? "pause.fill" : "play.fill").font(.system(size: 19))
                            .foregroundStyle(look.onAccent).contentTransition(.symbolEffect(.replace))
                            .frame(width: 42,height: 42).background(look.accent.gradient, in: Circle())
                            .frame(width: 52,height: 52).contentShape(Circle())
                    }.glassEffect(.regular.interactive(), in: Circle())
                    Button { player.send("next") } label: {
                        Image(systemName: "forward.fill").frame(width: 40,height: 40).contentShape(Circle())
                    }.glassEffect(.regular.interactive(), in: Circle())
                }.font(.system(size: 14, weight: .semibold))
            }
            Spacer(minLength: 0)
            Knob(player: player, tint: look.accent)
        }.frame(width: Panel.plinth.width - 32,height: 52)
    }
}

@MainActor
final class MenuIcon: ObservableObject {
    let player = Player()
    @Published private(set) var icon = NSImage()
    private var animation: Timer?
    init() {
        player.onChange = { [weak self] in self?.updateIcon() }
        updateIcon()
        player.send("read")
        Timer.scheduledTimer(timeInterval: 1.5, target: self, selector: #selector(refresh), userInfo: nil, repeats: true)
    }
    @objc private func refresh() { player.send("read") }
    private func updateIcon() {
        animation?.invalidate()
        animation = nil
        drawIcon()
        if player.track.playing {
            let timer = Timer(timeInterval: 1/24, target: self, selector: #selector(drawIcon), userInfo: nil, repeats: true)
            RunLoop.main.add(timer, forMode: .common)
            animation = timer
        }
    }

    @objc private func drawIcon() {
        let image = NSImage(size: NSSize(width: 20, height: 20))
        image.lockFocus()
        let rim = NSBezierPath(ovalIn: NSRect(x: 0.5, y: 0.5, width: 19, height: 19))
        NSColor.black.setFill()
        rim.fill()
        NSColor.white.withAlphaComponent(0.75).setStroke()
        rim.stroke()
        let label = NSRect(x: -7, y: -7, width: 14, height: 14)
        var transform = AffineTransform()
        transform.translate(x: 10, y: 10)
        transform.rotate(byDegrees: -player.rotation(Date()))
        (transform as NSAffineTransform).concat()
        NSBezierPath(ovalIn: label).addClip()
        NSColor(white: 0.84, alpha: 1).setFill()
        label.fill()
        if let art = player.art {
            art.draw(in: label)
        } else {
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: -2, y: 3, width: 4, height: 2)).fill()
        }
        NSColor.black.setFill()
        NSBezierPath(ovalIn: NSRect(x: -1, y: -1, width: 2, height: 2)).fill()
        image.unlockFocus()
        image.isTemplate = false
        icon = image
    }


}

@main
struct SpotiBarApp: App {
    @StateObject private var menu = MenuIcon()

    var body: some Scene {
        MenuBarExtra {
            Panel(player: menu.player)
        } label: {
            Image(nsImage: menu.icon).renderingMode(.original).accessibilityLabel("SpotiBar")
        }
        .menuBarExtraStyle(.window)
    }
}
