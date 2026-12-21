#!/usr/bin/env python3
"""Makes AdApp.swift: the app's own drawing code, changed only so that a film can be made from it.

  1. Nothing animates by itself. Every moving value is set for each frame by the ad's timeline.
  2. The hand-drawn layers (record, tonearm, knob) are drawn at the camera's zoom, so close-ups stay sharp.

Usage: patch.py <SpotiBar.swift> <AdApp.swift>
"""
import sys

src, out = sys.argv[1], sys.argv[2]
s = open(src).read()


def sub(old, new, count=1):
    global s
    found = s.count(old)
    assert found == count, f"expected {count} of {old!r}, found {found}"
    s = s.replace(old, new)


sub("@main\nstruct SpotiBarApp", "struct SpotiBarApp")

# The record's turn comes from the timeline.
sub("        angle + (track.playing ? date.timeIntervalSince(start)*90 : 0)\n",
    "        AdState.shared.spin\n")

# Each drawn view watches the timeline, so it redraws on every frame.
for name in ["Vinyl", "Tonearm", "TonearmBase", "Knob", "Panel"]:
    sub(f"struct {name}: View {{\n", f"struct {name}: View {{\n    @ObservedObject var ad = AdState.shared\n")

# Canvases draw at the camera's zoom.
first = s.index("            Canvas { ctx, size in\n")
second = s.index("            Canvas { ctx, size in\n", first + 1)
third = s.index("            Canvas { ctx, size in\n", second + 1)
assert s.count("            Canvas { ctx, size in\n") == 3
line = "            Canvas { ctx, size in\n"
s = (s[:third] + "            Canvas { ctx, size0 in\n                let size = hiRes(&ctx, size0, AdState.shared.hiKnob)\n" + s[third + len(line):])
s = s.replace(line, "            Canvas { ctx, size0 in\n                let size = hiRes(&ctx, size0, AdState.shared.hiDeck)\n")
sub("        Canvas { ctx, _ in\n", "        Canvas { ctx, size0 in\n            _ = hiRes(&ctx, size0, AdState.shared.hiDeck)\n", 2)

sub("            }\n            TimelineView(.animation(minimumInterval: 1/30, paused: !player.track.playing)) { time in\n",
    "            }.hi(264, 264, ad.hiDeck)\n            Group { let time = AdClock()\n")
sub("            }\n        }.frame(width: 264,height: 264)\n",
    "            }.hi(264, 264, ad.hiDeck)\n        }.frame(width: 264,height: 264)\n")
sub("        }.frame(width: Tonearm.frame.width, height: Tonearm.frame.height)\n        .rotationEffect(",
    "        }.hi(Tonearm.frame.width, Tonearm.frame.height, ad.hiDeck)\n        .rotationEffect(")
sub("        }.frame(width: Tonearm.frame.width, height: Tonearm.frame.height).allowsHitTesting(false)\n",
    "        }.hi(Tonearm.frame.width, Tonearm.frame.height, ad.hiDeck).allowsHitTesting(false)\n")
sub("            }.frame(width: 36,height: 36).shadow(", "            }.hi(36, 36, ad.hiKnob).shadow(")
sub("""            Image(systemName: level > 0 ? "speaker.wave.2.fill" : "speaker.slash.fill").font(.system(size: 7.5, weight: .semibold))
                .foregroundStyle(.secondary).offset(y: 22)
""", """            Image(systemName: level > 0 ? "speaker.wave.2.fill" : "speaker.slash.fill").font(.system(size: 7.5*ad.hiKnob, weight: .semibold))
                .foregroundStyle(.secondary).fixedSize().scaleEffect(1/ad.hiKnob).frame(width: 16, height: 12).offset(y: 22)
""")

# The tonearm: how far it has swung over, and how far it has dropped, come from the timeline.
sub("        guard playing else { return Tonearm.parked }\n", "")
sub("        return (bearing - swing) * 180 / .pi - 90\n",
    "        return Tonearm.parked + ((bearing - swing) * 180 / .pi - 90 - Tonearm.parked) * ad.swung\n")
sub("        .animation(scrubbing ? .easeOut(duration: 0.1) : .linear(duration: 1.45), value: progress)\n", "")
sub("        .animation(.easeInOut(duration: 0.68).delay(playing ? 0 : 0.14), value: playing)\n", "")
sub("        .shadow(color: .black.opacity(0.4),radius: playing ? 1.2 : 4,x: 2,y: playing ? 2 : 7)\n",
    "        .shadow(color: .black.opacity(0.4),radius: 4 - 2.8*ad.drop,x: 2,y: 7 - 5*ad.drop)\n")
sub("        .animation(.easeInOut(duration: 0.16).delay(playing ? 0.68 : 0), value: playing)\n", "")

# The knob follows the volume it is given.
sub("        .animation(player.draftVolume == nil ? .easeOut(duration: 0.2) : nil, value: level)\n", "")

# The panel: no cross-fade between covers, and the rim's fill and grip come from the timeline.
sub("        .preferredColorScheme(look.dark ? .dark : .light)\n", "")
sub("        .animation(.easeInOut(duration: 0.6), value: player.artwork?.id)\n", "")
sub("        let progress = song.duration > 0 ? min(1, max(0, (player.draftPosition ?? song.position)/song.duration)) : 0\n",
    "        let progress = ad.glide ?? (song.duration > 0 ? min(1, max(0, (player.draftPosition ?? song.position)/song.duration)) : 0)\n")
sub("style: StrokeStyle(lineWidth: scrubbing ? 5.6 : 3.4, lineCap: .round))", "style: StrokeStyle(lineWidth: 3.4 + 2.2*ad.grip, lineCap: .round))")
sub("                    .animation(scrubbing ? nil : .linear(duration: 1.45), value: progress)\n", "")
sub("                    .animation(.easeOut(duration: 0.15), value: scrubbing)\n", "")

assert ".animation(" not in s.replace("TimelineView(.animation", ""), "an animation is left in the app code"

s += '''

// MARK: - Added for the ad

/// Everything the ad's timeline sets for a frame. Setting `t` last redraws every view that watches it.
@MainActor
final class AdState: ObservableObject {
    static let shared = AdState()
    @Published var t = 0.0
    var frame = 0
    /// Degrees the record's label has turned.
    var spin = 0.0
    /// How far round the rim is filled, 0 to 1. Nil leaves it to the song's position.
    var glide: Double? = 0
    /// 0 to 1 as the rim thickens under the pointer.
    var grip = 0.0
    /// 0 with the arm parked, 1 with it over the groove; then 0 to 1 as it lowers onto the record.
    var swung = 0.0, drop = 0.0
    /// How many times their size the deck's and the knob's canvases are drawn at.
    var hiDeck = 1.0, hiKnob = 1.0
}

struct AdClock { let date = Date() }

/// Scales a canvas's drawing by `k`, and gives back the size its drawing code expects.
func hiRes(_ ctx: inout GraphicsContext, _ size: CGSize, _ k: Double) -> CGSize {
    ctx.scaleBy(x: k, y: k)
    return CGSize(width: size.width/k, height: size.height/k)
}

extension View {
    /// Lays a canvas out `k` times its size and scales it back, so it holds `k` times the detail.
    func hi(_ width: Double, _ height: Double, _ k: Double) -> some View {
        frame(width: width*k, height: height*k).scaleEffect(1/k).frame(width: width, height: height)
    }
}
'''
open(out, "w").write(s)
print("wrote", out)
