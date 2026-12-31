#!/bin/bash
# Takes the README's pictures of the app (light and dark) on a made-up workspace.
# usage: scripts/pictures.sh     (after `make app`; about 6 seconds)
set -euo pipefail
cd "$(dirname "$0")/.."
app="$PWD/build/sightline"; out="$PWD/docs/images"; work="$(mktemp -d)"
mkdir -p "$out" "$work/home"; bash scripts/demo.sh "$work/atlas" >/dev/null
# A throwaway home: no personal prompt, settings or folder names in the pictures.
export HOME="$work/home" ENV="$work/home/.profile" SHELL=/bin/sh GIT_PAGER=cat BASH_SILENCE_DEPRECATION_WARNING=1
settings="$HOME/Library/Application Support/io.github.farhancdr.sightline.blood"; mkdir -p "$settings"
echo '{"terminal":false}' > "$settings/settings.json"
echo 'PS1="atlas/services/api \$ "' > "$HOME/.profile"
shot() { local name=$1; shift; "$app" "$work/atlas" --shot "$out/$name-$t.png" --theme $t --repo services/api "$@"; }
for t in dark light; do
  shot diff --select src/session.ts &
  shot editor --panel files --open services/api/src/session.ts:24 &
  shot markdown --panel files --open services/api/README.md --preview &
  shot search --panel search --grep session --open services/api/src/session.ts:24 &
  shot terminal --select src/session.ts --inline --term "clear; git log --oneline; git status --short" &
  wait
done
for f in "$out"/*.png; do sips -Z 2000 "$f" >/dev/null; done
