import SwiftUI
import AppKit

/// Draws a made-up square cover and returns it as PNG data.
func cover(_ draw: (CGContext, CGFloat) -> Void) -> Data {
    let side = 640
    let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side*4,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    draw(ctx, CGFloat(side))
    return NSBitmapImageRep(cgImage: ctx.makeImage()!).representation(using: .png, properties: [:])!
}

func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }

let sun = cover { c, s in
    let g = CGGradient(colorsSpace: nil, colors: [rgb(0.80, 0.28, 0.22), rgb(0.95, 0.62, 0.34), rgb(0.96, 0.64, 0.70)] as CFArray, locations: [0, 0.5, 1])!
    c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 0, y: s), options: [])
    c.saveGState()
    c.translateBy(x: s*0.3, y: s*0.75); c.rotate(by: -0.6)
    for i in 0..<9 {
        c.setFillColor(rgb(0.78, 0.25, 0.22, 0.55))
        c.fill(CGRect(x: -s, y: CGFloat(i)*22, width: s*2, height: 9))
    }
    c.restoreGState()
    c.setFillColor(rgb(0.99, 0.93, 0.78))
    c.fillEllipse(in: CGRect(x: s*0.32, y: s*0.32, width: s*0.36, height: s*0.36))
}

let swim = cover { c, s in
    c.setFillColor(rgb(0.06, 0.20, 0.28)); c.fill(CGRect(x: 0, y: 0, width: s, height: s))
    for (x, y, r, a) in [(0.30, 0.62, 0.30, 0.9), (0.62, 0.70, 0.24, 0.8), (0.70, 0.36, 0.22, 0.65), (0.36, 0.30, 0.20, 0.55), (0.52, 0.50, 0.16, 0.9)] {
        c.setFillColor(rgb(0.28, 0.62, 0.70, a))
        c.fillEllipse(in: CGRect(x: s*(x - r/2), y: s*(y - r/2), width: s*r, height: s*r))
    }
    c.setFillColor(rgb(0.98, 0.72, 0.35))
    c.fillEllipse(in: CGRect(x: s*0.47, y: s*0.20, width: s*0.05, height: s*0.05))
}

let violet = cover { c, s in
    c.setFillColor(rgb(0.09, 0.03, 0.20)); c.fill(CGRect(x: 0, y: 0, width: s, height: s))
    c.saveGState()
    c.translateBy(x: s/2, y: s/2); c.rotate(by: 0.32)
    let stripes = [rgb(0.96, 0.30, 0.66), rgb(0.30, 0.42, 0.98), rgb(0.58, 0.26, 0.92), rgb(0.96, 0.30, 0.66), rgb(0.30, 0.42, 0.98)]
    for (i, colour) in stripes.enumerated() {
        c.setFillColor(colour)
        c.fill(CGRect(x: -s*0.42 + CGFloat(i)*s*0.13, y: -s, width: s*0.07, height: s*2))
    }
    c.restoreGState()
    c.setStrokeColor(rgb(0.98, 0.85, 0.30)); c.setLineWidth(6)
    c.strokeEllipse(in: CGRect(x: s*0.68, y: s*0.40, width: s*0.14, height: s*0.14))
}

@MainActor
func player(_ title: String, _ artist: String, _ art: Data?, playing: Bool = true, at position: Double, of duration: Double = 312, volume: Double = 62) -> Player {
    let p = Player()
    p.track = Track(title: title, artist: artist, cover: "x", playing: playing, connected: true, position: position, duration: duration, volume: volume)
    p.artwork = art.flatMap { Artwork(data: $0) }
    return p
}
