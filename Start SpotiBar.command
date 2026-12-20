#!/bin/zsh
set -eu
cd "${0:A:h}"
app="$PWD/build/SpotiBar.app"
binary="$app/Contents/MacOS/SpotiBar"
if [[ ! -x "$binary" ]]; then
  echo "SpotiBar executable missing. Rebuilding…"
  ./build.sh
fi
echo "Starting SpotiBar menu bar app…"
"$binary"
echo "SpotiBar exited."
read -k 1 "?Press any key to close this window."
