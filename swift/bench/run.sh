#!/bin/bash
# Builds both harnesses, checks that they give byte-identical results, then times them in alternation.
# usage: swift/bench/run.sh [work-folder]     (about 2 minutes; needs Xcode, python3 and blood)
set -euo pipefail
cd "$(dirname "$0")/../.."
export PATH="$HOME/.blood/bin:$PATH" DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
work="${1:-$(mktemp -d)}"; bin=swift/build/bench; mkdir -p "$bin"
python3 swift/bench/inputs.py "$work/in" "$PWD" & python3 swift/bench/load_inputs.py "$work/in/big" & wait
(cd src && blood build --release sightline.bench.main -o ../$bin/blood) & building=$!
xcrun swiftc -O -wmo -swift-version 5 -target arm64-apple-macos14 -o $bin/swift swift/bench/main.swift \
  swift/Sources/Sightline/Git/*.swift swift/Sources/Sightline/Store/{RepoScanner,FileIndex,WorkspaceSearch}.swift \
  swift/Sources/Sightline/Support/Palette.swift swift/Sources/Sightline/Editor/{Language,SyntaxHighlighter}.swift
wait $building
$bin/swift dump "$work/in" "$work/swift.txt" & dumping=$!
$bin/blood dump "$work/in" "$work/blood.txt"; wait $dumping
# Timings never overlap: anything running beside them would change the numbers.
cmp "$work/swift.txt" "$work/blood.txt" && echo "identical results: $(wc -l < "$work/swift.txt") lines"
for round in 1 2; do for x in swift blood; do $bin/$x bench "$work/in" > "$work/$x-$round.tsv"; done; done
echo "operation | SwiftUI app ms | Blood ms | times faster   (median, second round)"
paste "$work/swift-2.tsv" "$work/blood-2.tsv" | awk -F'\t' 'NF>5 {printf "%-34s %10s %10s %7.1fx\n", $1, $2, $6, $2/$6}'
