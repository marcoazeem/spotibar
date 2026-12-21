import SwiftUI
import AppKit
import ImageIO

// The SpotiBar ad: 15 seconds, 9:16, drawn by the app's own code one frame at a time.
// The stage is 1080 x 1920 points and is captured at two pixels a point, so a frame is 2160 x 3840.

/// Sets every moving value for the frame at `t`.
@MainActor
func setFrame(_ t: Double, index: Int, low: Player, ultra: Player, night: Player) {
    let ad = AdState.shared, camera = Camera.at(t)
    ad.frame = index
    ad.spin = 90*t
    ad.glide = Motion.progress(t)
    ad.grip = ramp(t, Beat.press, Beat.press + 0.12) - ramp(t, Beat.release, Beat.release + 0.15)
    ad.swung = inOutCubic(ramp(t, Beat.armSwings, Beat.armLands))
    ad.drop = ramp(t, Beat.armLands, Beat.armDown)
    // Drawn a little larger than shown, so the canvases are sharp but not gritty.
    ad.hiDeck = min(9, max(0.5, 1.4*camera.z*Panel.scale))
    ad.hiKnob = min(24, max(0.5, 1.4*camera.z))
    for player in [low, ultra, night] { player.track.volume = Motion.volume(t) }
    low.track.position = 106 + max(0, t - Beat.rimFills)
    ultra.track.position = max(0, t - Beat.sweep1)
    night.track.position = t < Beat.press ? max(0, t - Beat.sweep2) : Motion.progress(t)*night.track.duration
    ad.t = t
}

// MARK: - Words

/// One line of words. Each word slides up into place from under the line, and leaves upward the same way.
struct Line: View {
    let words: [String]
    var font = "Inter28pt-SemiBold"
    var size = 81.0
    var color = Color.white
    let t: Double
    let enter: Double
    var leave = Double.infinity
    var stagger = 0.07
    /// How many words came before this line.
    var first = 0

    var body: some View {
        let height = size*1.24
        HStack(spacing: size*0.235) {
            ForEach(Array(words.enumerated()), id: \.offset) { i, word in
                let n = Double(first + i)
                let up = outQuint(ramp(t, enter + stagger*n, enter + stagger*n + 0.6))
                let off = inCubic(ramp(t, leave + 0.04*n, leave + 0.04*n + 0.3))
                Text(word).font(.custom(font, size: size)).tracking(-size*0.03).foregroundStyle(color).fixedSize()
                    .offset(y: height*(1 - up) - height*off)
            }
        }.frame(height: height).clipped()
    }
}

struct Headline: View {
    let lines: [[String]]
    let t: Double
    let enter: Double
    var leave = Double.infinity

    var body: some View {
        VStack(spacing: -4) {
            ForEach(Array(lines.enumerated()), id: \.offset) { i, words in
                Line(words: words, t: t, enter: enter, leave: leave, first: lines[..<i].reduce(0) { $0 + $1.count })
            }
        }.shadow(color: .black.opacity(0.4), radius: 14, y: 4).frame(width: 1080)
    }
}

// MARK: - The menu bar

/// A close look at a Mac's menu bar, with the bezel above it. It grows with the push-in, then slides off the top.
struct BarWorld: View {
    let t: Double
    /// The line of words is drawn apart from the bar, so it can sit above the record and the light.
    let words: Bool

    var body: some View {
        let grown = Camera.at(t).z/Camera.at(1.9).z
        // Up to 1.9 seconds the bar grows with its record. After that the record outgrows it.
        let scale = pow(grown, 1 - 0.58*inOutCubic(ramp(t, 1.9, 2.3)))
        let rise = -1750*inOutCubic(ramp(t, Beat.barLeaves, Beat.barGone))
        ZStack(alignment: .topLeading) {
            if words {
                Headline(lines: [["That", "little", "record"], ["in", "your", "menu", "bar"]], t: t, enter: Beat.line1In).offset(y: 380)
            } else {
                Rectangle().fill(.black).frame(width: 5000, height: 3876).offset(x: -1960, y: -3000)
                Rectangle().fill(Color(white: 0.16).opacity(0.92)).frame(width: 5000, height: 168).offset(x: -1960, y: 876)
                Group {
                    HStack(spacing: 84) { Image(systemName: "wifi"); Image(systemName: "magnifyingglass") }
                        .frame(width: 403, height: 168, alignment: .trailing).offset(y: 876)
                    HStack(spacing: 84) { Image(systemName: "battery.75percent"); Text("9:41").font(.system(size: 57, weight: .medium)) }
                        .frame(width: 403, height: 168, alignment: .leading).offset(x: 677, y: 876)
                }.font(.system(size: 63, weight: .medium)).foregroundStyle(.white)
            }
        }
        .frame(width: 1080, height: 1920, alignment: .topLeading)
        .scaleEffect(scale).offset(y: rise)
    }
}

// MARK: - The stage

/// The shape the panel is seen through as it opens: the record's circle, growing into the popover.
struct Opening: Shape {
    var e: Double
    func path(in rect: CGRect) -> Path {
        let half = CGSize(width: mix(108.3, 142, e), height: mix(108.3, 186, e))
        let centre = mix(Motion.spindle, CGPoint(x: 142, y: 186), e)
        return Path(roundedRect: CGRect(x: centre.x - half.width, y: centre.y - half.height, width: 2*half.width, height: 2*half.height),
                    cornerRadius: mix(108.3, 22, e), style: .circular)
    }
}

/// A circle growing from a point; once it has covered the frame it is the whole frame.
struct Sweep: Shape {
    var centre: CGPoint, radius: Double, whole: Bool
    func path(in rect: CGRect) -> Path {
        whole ? Path(rect) : Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: 2*radius, height: 2*radius))
    }
}

/// The frame's number as a row of black and white cells under the picture, to tell when a capture is the frame asked for.
struct Marker: View {
    let frame: Int
    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<16, id: \.self) { bit in
                Rectangle().fill(frame >> bit & 1 == 1 ? Color.white : Color.black).frame(width: 6, height: 2)
            }
        }.offset(y: 1920)
    }
}

struct Stage: View {
    @ObservedObject var ad = AdState.shared
    let low: Player, ultra: Player, night: Player
    let icon: NSImage

    static let popover = RoundedRectangle(cornerRadius: 22, style: .continuous)
    /// The fingertip in the pointer's symbol, as a share of its font size.
    static let fingertip = CGPoint(x: 0.30, y: 0.14)

    var body: some View {
        let t = ad.t, camera = Camera.at(t)
        ZStack(alignment: .topLeading) {
            Color.black
            // Each cover's world lies over the last, and is seen through a circle growing from the spindle.
            if t < Beat.sweep1 + Beat.sweepTime + 0.1 { world(low, camera, t, first: true) }
            if t > Beat.sweep1 - 0.3, t < Beat.sweep2 + Beat.sweepTime + 0.1 {
                world(ultra, camera, t, first: false)
                    .mask(alignment: .topLeading) { sweep(t, Beat.sweep1, Beat.sweepTime, from: camera.screen(Motion.spindle)) }
            }
            if t > Beat.sweep2 - 0.3, t < Beat.sweep3 + Beat.sweep3Time + 0.1 {
                world(night, camera, t, first: false)
                    .mask(alignment: .topLeading) { sweep(t, Beat.sweep2, Beat.sweepTime, from: camera.screen(Motion.spindle)) }
            }
            // The light falls off toward the top of the frame, where the words are.
            LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.32), .init(color: .black.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom).frame(width: 1080, height: 750)
            if t < Beat.barGone { BarWorld(t: t, words: true) }
            if t > Beat.line2In - 0.1, t < Beat.line2Out + 0.6 {
                Headline(lines: [["is", "a", "whole", "turntable."]], t: t, enter: Beat.line2In, leave: Beat.line2Out).offset(y: 270)
            }
            if t > Beat.line3In - 0.1, t < Beat.line3Out + 0.6 {
                Headline(lines: [["It", "wears", "the"], ["album’s", "colours."]], t: t, enter: Beat.line3In, leave: Beat.line3Out).offset(y: 222)
            }
            if t > Beat.line4In - 0.1, t < Beat.line4Out + 0.6 {
                Headline(lines: [["Drag", "the", "rim"], ["to", "skip", "ahead."]], t: t, enter: Beat.line4In, leave: Beat.line4Out).offset(y: 222)
            }
            if t > Beat.line5In - 0.1, t < Beat.line5Out + 0.6 {
                Headline(lines: [["Turn", "it", "up."]], t: t, enter: Beat.line5In, leave: Beat.line5Out).offset(y: 270)
            }
            if t > Beat.pointerIn, t < Beat.pointerOut { pointer(t, camera) }
            if t > Beat.sweep3 - 0.3 {
                EndCard(t: t, icon: icon, from: camera.screen(Motion.knob))
                    .mask(alignment: .topLeading) { sweep(t, Beat.sweep3, Beat.sweep3Time, from: camera.screen(Motion.knob)) }
            }
            Marker(frame: ad.frame)
        }
        .frame(width: 1080, height: 1922, alignment: .topLeading).clipped()
    }

    /// A circle with a clean edge, growing from `from` until it covers the frame.
    private func sweep(_ t: Double, _ start: Double, _ time: Double, from centre: CGPoint) -> some View {
        let e = ramp(t, start, start + time)
        return Sweep(centre: centre, radius: 1320*(1 - pow(1 - e, 2.6)), whole: e >= 1).frame(width: 1080, height: 1920)
    }

    /// One cover's world: its colours as the studio's light, and the panel as the camera sees it.
    private func world(_ player: Player, _ camera: Camera, _ t: Double, first: Bool) -> some View {
        let spindle = camera.screen(Motion.spindle)
        // The menu bar icon's white edge, which thins away as the record grows out of the bar.
        let edge = t <= 1.9 ? 4.8*camera.z/Camera.at(1.9).z : 4.8*(1 - outCubic(ramp(t, 1.9, 2.5)))
        return ZStack(alignment: .topLeading) {
            Color.black
            Backdrop(artwork: player.artwork, dark: true).frame(width: 1080, height: 1920)
                .scaleEffect(1.25 + 0.012*t).blur(radius: 110).opacity(0.62)
            if first, t < Beat.barGone { BarWorld(t: t, words: false) }
            Panel(player: player).containerShape(Stage.popover).clipShape(Stage.popover)
                .mask(alignment: .topLeading) {
                    Opening(e: outQuart(ramp(t, Beat.plinthOpens, Beat.plinthOpen))).frame(width: 284, height: 372)
                }
                .scaleEffect(camera.z, anchor: .topLeading)
                .offset(x: camera.a.x - camera.z*camera.c.x, y: camera.a.y - camera.z*camera.c.y)
            if first, edge > 0.05 {
                Circle().strokeBorder(.white.opacity(0.75), lineWidth: edge)
                    .frame(width: 216.6*camera.z, height: 216.6*camera.z).position(spindle)
                    .frame(width: 1080, height: 1920)
            }
        }.frame(width: 1080, height: 1920, alignment: .topLeading).clipped()
    }

    private func pointer(_ t: Double, _ camera: Camera) -> some View {
        let tip = camera.screen(Motion.pointer(t)), size = 17.5*camera.z
        let pressed = ramp(t, Beat.press - 0.03, Beat.press + 0.07) - ramp(t, Beat.release, Beat.release + 0.1)
        return Image(systemName: "hand.point.up.left.fill").font(.system(size: size)).foregroundStyle(.white)
            .shadow(color: .black.opacity(0.55), radius: size*0.1, y: size*0.05).fixedSize()
            .scaleEffect(1 - 0.08*pressed, anchor: UnitPoint(x: 0.3, y: 0.15))
            .offset(x: tip.x - Stage.fingertip.x*size, y: tip.y - Stage.fingertip.y*size)
    }
}

// MARK: - The end card

/// A magnifying glass drawn here, for the search box.
struct Lens: View {
    let color: Color
    var body: some View {
        ZStack {
            Circle().strokeBorder(color, lineWidth: 5.5).frame(width: 30, height: 30).offset(x: -4, y: -4)
            Capsule().fill(color).frame(width: 5.5, height: 17).rotationEffect(.degrees(-45)).offset(x: 12.5, y: 12.5)
        }.frame(width: 42, height: 42)
    }
}

struct EndCard: View {
    let t: Double
    let icon: NSImage
    /// The knob's cap on the stage: the artwork's record starts on it.
    let from: CGPoint

    static let field = Color(.sRGB, red: 247.0/255, green: 186.0/255, blue: 54.0/255)
    static let ink = Color(white: 0.1)
    /// The record in the icon's artwork, on the artwork's 900-point square.
    static let record = CGPoint(x: 396.7, y: 449.2), recordWidth = 426.7
    static let address = "github.com/marcoazeem/spotibar"

    var body: some View {
        let e = outCubic(ramp(t, Beat.artMoves, Beat.artLands))
        let cap = 27.6*Camera.at(Beat.sweep3).z
        let scale = mix(cap/EndCard.recordWidth, 1, e)
        let at = mix(from, CGPoint(x: 90 + EndCard.record.x, y: 104 + EndCard.record.y), e)
        ZStack(alignment: .topLeading) {
            EndCard.field
            Image(nsImage: icon).resizable().interpolation(.high).frame(width: 900, height: 900)
                .mask(Rectangle().padding(102))
                .scaleEffect(scale, anchor: UnitPoint(x: EndCard.record.x/900, y: EndCard.record.y/900))
                .offset(x: at.x - EndCard.record.x, y: at.y - EndCard.record.y)
            Line(words: ["SpotiBar"], font: "Inter28pt-Bold", size: 138, color: EndCard.ink, t: t, enter: Beat.nameIn)
                .frame(width: 1080).offset(y: 915)
            Line(words: ["A", "turntable", "for", "your", "Mac’s", "menu", "bar."], font: "Inter28pt-Medium", size: 46.5,
                 color: EndCard.ink.opacity(0.85), t: t, enter: Beat.tagIn, stagger: 0.03)
                .frame(width: 1080).offset(y: 1108)
            pill.frame(width: 1080, height: 124).clipped().offset(y: 1230)
            Line(words: ["Free.", "macOS", "26", "or", "later.", "Not", "affiliated", "with", "Spotify."], font: "Inter28pt-Medium", size: 31.5,
                 color: EndCard.ink.opacity(0.7), t: t, enter: Beat.smallIn, stagger: 0.02)
                .frame(width: 1080).offset(y: 1396)
        }.frame(width: 1080, height: 1920, alignment: .topLeading)
    }

    /// The search box slides up into place, then the address types itself in.
    private var pill: some View {
        let full = EndCard.address
        let typed = Int((Double(full.count)*ramp(t, Beat.typeFrom, Beat.typeTo)).rounded(.down))
        let up = outQuint(ramp(t, Beat.pillIn, Beat.pillIn + 0.6))
        let caret = t < Beat.typeTo || Int((t - Beat.typeTo)/0.45) % 2 == 1
        return HStack(spacing: 22) {
            Lens(color: EndCard.ink.opacity(0.55))
            ZStack(alignment: .leading) {
                Text(full).hidden().padding(.trailing, 24)
                HStack(spacing: 4) {
                    Text(String(full.prefix(typed)))
                    Rectangle().fill(EndCard.ink).frame(width: 3.5, height: 50).opacity(caret ? 1 : 0)
                }
            }.font(.custom("Inter28pt-SemiBold", size: 43.5)).tracking(-0.6).foregroundStyle(EndCard.ink)
        }
        .padding(.horizontal, 46).frame(height: 120).background(.white, in: Capsule())
        .offset(y: 130*(1 - up))
    }
}

// MARK: - Rendering

typealias Capture = @convention(c) (CGRect, UInt32, UInt32, UInt32) -> Unmanaged<CGImage>?

@main
struct AdMain {
    @MainActor
    static func main() {
        let args = Array(CommandLine.arguments.dropFirst())
        guard args.count >= 2, ["stills", "frames"].contains(args[0]) else {
            print("""
            usage: ad stills <folder> <scale> <seconds> ...   one PNG for each time, at `scale` of full size
                   ad frames <folder> [from] [to]             every frame from one time to another, full size
            """)
            exit(2)
        }
        let folder = args[1]
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        var jobs = [(index: Int, t: Double, name: String)]()
        var scale = 1.0
        if args[0] == "stills" {
            scale = args.count > 2 ? Double(args[2]) ?? 0.5 : 0.5
            for (i, arg) in args.dropFirst(3).enumerated() {
                guard let t = Double(arg) else { continue }
                jobs.append((i + 1, t, String(format: "t_%05.2f.png", t)))
            }
        } else {
            let from = args.count > 2 ? Double(args[2]) ?? 0 : 0, to = args.count > 3 ? Double(args[3]) ?? Beat.total : Beat.total
            for f in Int((from*Beat.fps).rounded())..<Int((to*Beat.fps).rounded()) {
                jobs.append((f + 1, Double(f)/Beat.fps, String(format: "f_%05d.png", f)))
            }
        }
        guard !jobs.isEmpty else { print("nothing to draw"); exit(2) }

        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let low = player("Low Sun", "Marlowe Vale", sun, at: 106, of: 312, volume: 38)
        let ultra = player("Ultraviolet Hour", "Neon Atlas", violet, at: 0, of: 228, volume: 38)
        let night = player("Night Swim", "The Tidewaters", swim, at: 0, of: 276, volume: 38)
        let iconPath = ProcessInfo.processInfo.environment["AD_ICON"] ?? "spotibaricon.png"
        guard let icon = NSImage(contentsOfFile: iconPath) else { print("no icon at \(iconPath)"); exit(1) }

        setFrame(jobs[0].t, index: jobs[0].index, low: low, ultra: ultra, night: night)
        let host = NSHostingView(rootView: Stage(low: low, ultra: ultra, night: night, icon: icon).environment(\.appearsActive, true))
        let win = NSWindow(contentRect: NSRect(x: -6000, y: 100, width: 1080, height: 1922), styleMask: .borderless, backing: .buffered, defer: false)
        win.isOpaque = true
        win.backgroundColor = .black
        win.hasShadow = false
        win.contentView = host
        win.orderFrontRegardless()

        let capture = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "CGWindowListCreateImage"), to: Capture.self)
        let sRGB = CGColorSpace(name: CGColorSpace.sRGB)!
        let little = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

        /// The window as it is now, in sRGB, and the frame number its marker shows.
        func grab() -> (CGContext, Int)? {
            guard let image = capture(.null, 1 << 3, UInt32(win.windowNumber), 1 | 1 << 3)?.takeRetainedValue(),
                  image.width == 2160, image.height == 3844,
                  let ctx = CGContext(data: nil, width: 2160, height: 3844, bitsPerComponent: 8, bytesPerRow: 2160*4, space: sRGB, bitmapInfo: little)
            else { return nil }
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: 2160, height: 3844))
            let pixels = ctx.data!.assumingMemoryBound(to: UInt8.self)
            var shown = 0
            for bit in 0..<16 where pixels[(3842*2160 + bit*12 + 6)*4 + 1] > 127 { shown |= 1 << bit }
            return (ctx, shown)
        }

        let writers = DispatchQueue(label: "png", attributes: .concurrent), written = DispatchGroup(), room = DispatchSemaphore(value: 6)
        func save(_ ctx: CGContext, as name: String) {
            guard let whole = ctx.makeImage(), var picture = whole.cropping(to: CGRect(x: 0, y: 0, width: 2160, height: 3840)) else { return }
            room.wait()
            writers.async(group: written) {
                defer { room.signal() }
                if scale != 1 {
                    let w = Int(2160*scale), h = Int(3840*scale)
                    let small = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w*4, space: sRGB, bitmapInfo: little)!
                    small.interpolationQuality = .high
                    small.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h))
                    picture = small.makeImage()!
                }
                let url = URL(fileURLWithPath: folder).appendingPathComponent(name) as CFURL
                guard let file = CGImageDestinationCreateWithURL(url, "public.png" as CFString, 1, nil) else { return }
                CGImageDestinationAddImage(file, picture, nil)
                CGImageDestinationFinalize(file)
            }
        }

        let began = Date()
        var done = 0
        func next() {
            guard done < jobs.count else {
                written.wait()
                print(String(format: "drew %d frames in %.0f s", jobs.count, Date().timeIntervalSince(began)))
                exit(0)
            }
            let job = jobs[done]
            setFrame(job.t, index: job.index, low: low, ultra: ultra, night: night)
            wait(for: job, tries: 0)
        }
        /// Waits until the window shows this frame, lets it settle for a moment, then keeps it.
        func wait(for job: (index: Int, t: Double, name: String), tries: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
                guard let (_, shown) = grab() else { print("capture failed"); exit(1) }
                if shown == job.index {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                        guard let (ctx, again) = grab(), again == job.index else { print("frame \(job.index) changed while it was captured"); exit(1) }
                        save(ctx, as: job.name)
                        done += 1
                        if done % 30 == 0 { print("\(done)/\(jobs.count)"); fflush(stdout) }
                        next()
                    }
                } else if tries < 400 {
                    wait(for: job, tries: tries + 1)
                } else {
                    print("frame \(job.index) never showed (window shows \(shown))")
                    exit(1)
                }
            }
        }
        // The glass needs a moment before the first frame.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { wait(for: jobs[0], tries: 0) }
        app.run()
    }
}
