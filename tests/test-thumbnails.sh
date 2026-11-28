#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
output="$(mktemp -d "${TMPDIR:-/tmp}/airquick-thumbnails.XXXXXX")"
trap 'rm -rf "$output"' EXIT
ffmpeg -nostdin -v error -f lavfi -i 'testsrc2=size=640x360:rate=1' -t 1 -c:v libx264 -pix_fmt yuv420p "$output/video.mp4"
swiftc iosApp/AirQuickApp/Transport/AirQuickThumbnails.swift iosApp/ThumbnailTests/main.swift -o "$output/tests"
"$output/tests" "$output"
python3 - <<'PY'
from pathlib import Path
source = Path('iosApp/AirQuickApp/AirQuickApp.swift').read_text()
sound = source.split('private func playEventSound', 1)[1].split('private func handle', 1)[0]
assert sound.index('setCategory(.ambient)') < sound.index('AVAudioPlayer(contentsOf:')
assert 'duckOthers' not in source and 'soloAmbient' not in source
print('Non-interrupting sound configuration check passed')
PY
