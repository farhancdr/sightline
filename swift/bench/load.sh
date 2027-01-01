#!/bin/bash
# Times both whole apps on a big workspace and on a document full of Mermaid diagrams.
# Then lets each scroll a 12,000-line diff and file for 5 seconds (needs a 120 Hz screen: a frame over 12.5 ms counts as late).
# usage: [ONLY=glide] swift/bench/load.sh [workspace repo document]     (repo and document relative to the workspace)
# Needs `make app` here and in the main folder. Without arguments it makes up a workspace. About 7 minutes; windows
# open and close on their own. Neither app's real settings are read or changed.
set -euo pipefail
cd "$(dirname "$0")/../.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
bin="$PWD/swift/build/bench"; work="$(cd "$(mktemp -d)" && pwd -P)"; id=io.github.farhancdr.sightline.bench; mkdir -p "$bin"
trap 'rm -rf "$work"; defaults delete $id >/dev/null 2>&1 || true' EXIT
xcrun swiftc -O -swift-version 5 -o "$bin/load" swift/bench/load.swift
if [ $# = 3 ]; then root="$(cd "$1" && pwd -P)"; repo="$2"; doc="$3"
else root="$(cd "${TMPDIR:-/tmp}" && pwd -P)/sightline-bench-workspace"; repo=platform; doc=architecture/ARCHITECTURE.md; python3 swift/bench/load_inputs.py "$root"; fi
# Both run as copies outside Documents: macOS asks before a new build may read there, and the clock would run on.
# The SwiftUI copy gets another id, so it keeps its preferences apart.
app="$work/Sightline.app"; cp -R swift/build/Sightline.app "$app"
plutil -replace CFBundleIdentifier -string $id "$app/Contents/Info.plist"; codesign --force --deep --sign - "$app" 2>/dev/null
# The same empty home and git settings for both.
export HOME="$work/home" SHELL=/bin/zsh GIT_CONFIG_GLOBAL=/dev/null
mine="$HOME/Library/Application Support/io.github.farhancdr.sightline.blood"; mkdir -p "$mine"; echo '{"terminal":false}' > "$mine/settings.json"
swift=("$app/Contents/MacOS/Sightline" -rootPath "$root" -terminalVisible NO -ApplePersistenceIgnoreState YES)
cp -R "build/Sightline Blood.app" "$work/Blood.app"
blood=("$work/Blood.app/Contents/MacOS/Sightline" "$root")
run() {   # name, seconds open, command...: 5 starts after one that doesn't count; the last stays open
    local name=$1; shift; "$bin/load" 0 "$@" >/dev/null
    for i in 1 2 3 4; do "$bin/load" 0 "$@"; done > "$work/runs"; "$bin/load" 14 "$@" >> "$work/runs"
    printf '%-28s %s\n' "$name" "$(sort -n "$work/runs" | awk 'NR==3 {t=$1} {c[NR]=$2; if (NR==1) lo=$1; hi=$1; if ($3>p) p=$3; if ($5>w) w=$5} END {printf "loaded %d ms (%d-%d)", t, lo, hi; n=asort_(c); printf ", CPU %d ms, peak %d MB, web processes %d", c[3], p, w} function asort_(x,  i,j,y) {for (i=1;i<=5;i++) for (j=i+1;j<=5;j++) if (x[j]<x[i]) {y=x[i];x[i]=x[j];x[j]=y}; return 5}'), after 15 s $(tail -1 "$work/runs" | cut -f4) MB"
}
glide() {   # name, command...: 5 runs of 5 seconds after a short one that doesn't count, median of each number
    local name=$1 tries=0; shift; "$bin/load" 0 "$@" >/dev/null; : > "$work/glide"
    # macOS doesn't draw a covered window: such a run is taken again.
    while [ "$(wc -l < "$work/glide")" -lt 5 ] && [ $tries -lt 12 ]; do tries=$((tries + 1)); "$bin/load" glide "$@" | awk '$9 > 100' >> "$work/glide"; done
    if [ "$(wc -l < "$work/glide")" -lt 5 ]; then echo "$name: the window was covered too often; leave the Mac alone meanwhile"; return; fi
    local m=(); for f in 1 2 3 4 5 6 7 8 9; do m+=("$(cut -f$f "$work/glide" | sort -n | sed -n 3p)"); done
    printf '%-24s %s frames a second, %s%% late, slowest %s ms, CPU %s%% + window server %s%%, GPU %s%% + window server %s%%, %s points, %s seen a second\n' "$name" "${m[@]}"
    sed 's/^/    /' "$work/glide"
}
if [ "${ONLY:-}" != glide ]; then
echo "$(find "$root" -name .git -maxdepth 8 -prune -not -path '*/node_modules/*' | wc -l | tr -d ' ') repos; $(git -C "$root/$repo" ls-files | wc -l | tr -d ' ') files and $(git -C "$root/$repo" status --porcelain | wc -l | tr -d ' ') changes in the open repo; $(grep -c '^ *```mermaid' "$root/$doc") diagrams in the document"
run "project, SwiftUI" "${swift[@]}" -lastRepoPath "$root/$repo"
run "project, Blood" "${blood[@]}" --repo "$repo"
run "document, SwiftUI" "${swift[@]}" -markdownPreview YES -openFile "$root/$doc"
run "document, Blood" "${blood[@]}" --repo "$(dirname "$doc")" --panel files --open "$doc" --preview
fi
if [ $# = 3 ]; then exit; fi
glide "scroll a diff, SwiftUI" "${swift[@]}" -lastRepoPath "$root/generated" -glide YES
glide "scroll a diff, Blood" "${blood[@]}" --repo generated --glide
glide "scroll a file, SwiftUI" "${swift[@]}" -openFile "$root/generated/client.ts" -glide YES
glide "scroll a file, Blood" "${blood[@]}" --repo generated --panel files --open generated/client.ts --glide
