#!/bin/bash
# Measures Parakeet v3 live and on a whole recording. Takes an audio file and its script, or
# reads script.txt aloud into a file with `say`. Never opens the microphone.
set -euo pipefail
[ $# -eq 0 ] || [ $# -eq 2 ] || { echo "Pass both an audio file and its script, or neither." >&2; exit 2; }
cd "$(dirname "$0")/../.."

build=.build/SpeechBench
models=$build/models/parakeet-tdt-0.6b-v3
audio=${1:-$build/say.wav}
script=${2:-Tools/SpeechBench/script.txt}

swift build -c release --package-path Tools/SpeechBench --scratch-path $build
bench=$(swift build -c release --package-path Tools/SpeechBench --scratch-path $build --show-bin-path)/SpeechBench
[ $# -gt 0 ] || say -v Samantha -f "$script" -o "$audio" --data-format=LEI16@16000

"$bench" download $models
find $models -type f -exec stat -f %z {} + | awk '{ s += $1 } END { printf "  size                              %.2f MB\n", s / 1e6 }'

# With the network denied, a run that passes also shows that a downloaded model needs none.
offline() { sandbox-exec -p '(version 1)(allow default)(deny network*)' "$bench" "$@"; }

# macOS prepares a model for the Neural Engine the first time it sees the files, so a copy loads
# as slowly as a new download.
copy=$(mktemp -d $build/first-load.XXXXXX)
trap 'rm -r "$copy"' EXIT
cp -R $models "$copy/"
echo "First load after a download"
offline whole "$copy/$(basename $models)" "$audio" "$script" | grep "model load"

offline whole $models "$audio" "$script"
offline unload $models "$audio" "$script"
# Chunk, context before and context after, in seconds. FluidAudio's window holds 15 s at most.
offline live $models "$audio" "$script" 2 11 2
offline live $models "$audio" "$script" 3 10 2
offline live $models "$audio" "$script" 5 8 2
offline live $models "$audio" "$script" 11 2 2
