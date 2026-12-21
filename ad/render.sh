#!/bin/bash
# Makes SpotiBar's 15-second ad: draws its 450 frames with the app's own drawing code, makes its music,
# and encodes the video.
#
# Needs macOS 26, Xcode's command line tools, ffmpeg, and the Inter fonts (28pt SemiBold, Bold and Medium) installed.
# Usage: ad/render.sh
#
# Writes spotibar-ad-1080p.mp4 beside this script, and the 4K video, the music and everything else it makes
# into ad/build/, which git ignores.
#
# Every time is in the Beat block at the top of Timeline.swift, which the picture (Ad.swift) and the music
# (Music.swift) both read. patch.py turns SpotiBar.swift into a copy that can be stepped a frame at a time;
# it stops with an error if the app's drawing code has changed since it was written.
set -eu
cd "$(dirname "$0")"
app="$(cd .. && pwd)"
work="$PWD/build"
mkdir -p "$work"

python3 patch.py "$app/SpotiBar.swift" "$work/AdApp.swift"
swiftc -swift-version 5 -parse-as-library -O -module-cache-path "$work/cache" "$work/AdApp.swift" Covers.swift Timeline.swift Ad.swift -o "$work/ad"
swiftc -swift-version 5 -parse-as-library -O -module-cache-path "$work/cache" Timeline.swift Music.swift -o "$work/music"

rm -rf "$work/frames"
AD_ICON="$app/spotibaricon.png" "$work/ad" frames "$work/frames" 0 15

# The music, set to -14 LUFS, the loudness Instagram and TikTok play at.
"$work/music" "$work/music-raw.wav"
loud=$(ffmpeg -hide_banner -nostats -i "$work/music-raw.wav" -af ebur128 -f null - 2>&1 | grep -E "^ +I:" | tail -1 | awk '{print $2}')
gain=$(python3 -c "print(round(-14.0 - ($loud), 2))")
ffmpeg -hide_banner -loglevel error -y -i "$work/music-raw.wav" -af "volume=${gain}dB" -c:a pcm_s24le "$work/spotibar-ad-music.wav"

encode() {
  ffmpeg -hide_banner -loglevel error -y -framerate 30 -i "$work/frames/f_%05d.png" -i "$work/spotibar-ad-music.wav" -vf "$1" \
    -c:v libx264 -preset slow -crf "$2" -profile:v high -colorspace bt709 -color_primaries bt709 -color_trc bt709 -color_range tv \
    -c:a aac -b:a 256k -ar 48000 -shortest -movflags +faststart "$3"
}
encode "scale=out_color_matrix=bt709:out_range=limited,format=yuv420p" 15 "$work/spotibar-ad-4k.mp4"
encode "scale=1080:1920:flags=lanczos:out_color_matrix=bt709:out_range=limited,format=yuv420p" 14 "spotibar-ad-1080p.mp4"
echo "Made spotibar-ad-1080p.mp4, and the 4K video and the music in build/."
