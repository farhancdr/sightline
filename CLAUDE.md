# Sightline

Native macOS app for reviewing what AI agents changed across a workspace of many nested git repos: repo discovery with live
status, side-by-side/inline diffs, staging and commit, ⌘P across repos, `path:line` references, file explorer + editor,
Markdown preview, and one terminal per repo. Written in [Blood](https://github.com/anomalyco/blood) (pre-alpha, 0.0.28).
Sightline 1.0.0 ships when Blood reaches 1.0.0. User-facing docs: `README.md`.

`swift/` holds the first version (SwiftUI): own `Makefile`, `CLAUDE.md` and `BENCHMARK.md`. It isn't released any more, but its
gotchas about git, diffs and review marks are worth reading before changing the same thing here.

## Commands

```bash
make run ROOT=~/work    # build + open a folder
make test               # blood check + all tests; run after every change
make smoke              # opens the built app, fails if loading takes over 3 s
make app / dmg / install
make pictures           # README pictures (docs/images), after `make app`
swift scripts/render-assets.swift   # DMG background + README banner from Resources/Design/source
scripts/next-version.sh             # version CI would release next
```

Needs `~/.blood/bin` on PATH; run `blood` itself inside `src/`. Blood's own rules are in `~/.blood/default/share/skill/SKILL.md`.

## Layout

```
src/                 the package (one flat namespace: names, test helpers included, must be unique)
  main.blood         window loop, --shot/--ready options;  worker.blood  background jobs
  state.blood files.blood pane.blood           the App value and what changes it
  view.blood *_view.blood parts.blood          drawing;  menus.blood  menus, toolbar and shortcuts
  git.blood status.blood log.blood diff_doc.blood scan.blood search.blood file_index.blood
  edit.blood vim.blood highlight.blood markdown.blood term.blood note.blood
  mac_ui.m           title bar, menu bar, toolbar, Mermaid web view, picture decoding (C symbols are listed in package.blood)
  *_tests.blood
Resources/           Info.plist (version floor), icons, DMG background, Vendor/mermaid.min.js
.github/workflows/release.yml   push to main (app paths) → test, DMG, next patch release; pins the Blood version + checksum
```

## Rules and gotchas

- One `App` value: `state.blood` / `files.blood` change it from `Msg`s, `view.blood` / `code_view.blood` draw it, `worker.blood`
  does git and disk work and answers with `Done`. Answers can be late: check they still match what is on screen.
- Don't leave repeating timers armed. One 700 ms timer kept idle memory at 185 MB instead of 67 (every tick redraws).
- Jobs queue in `App.outbox`; `flush` sends them. Queue work outside the message handler and you must `flush` too, or it
  waits for the next message (up to the 30 s refresh). `make smoke` catches this at launch; unit tests don't.
- The menu bar, toolbar and right-click menus are one table in `menus.blood` (`shortcuts` reads its keys from it too);
  `mac_ui.m` draws them and queues what was clicked. Add an item there, not in Objective-C. ⌘ shortcuts reach the menu first.
- Blood's windows hide the title bar under the content: buttons cover it and double-click does nothing. `mac_ui.m` restores
  the normal one, and removes Blood's own "Close" item (its ⌘W closed the window instead of a tab). `--shot` pictures show only the content, never the title bar: check window changes in the real window.
- While a question (`overlay == .Ask`) is open, keys reach only its own buttons: give one the keyboard with `Focus.Answer`.
- Column widths live in `Settings` (`side_w`, `panel_w`), each with a `GRIP` wide edge after it; `SIDE_W`/`PANEL_W` are only the defaults.
- Drawing: `v.paint_rect`/`paint_text` come before a node's children, a node takes one `on_input`, and `v.stack` lays children over
  each other. An overlay needs its own `Focus` (as `Zoom`): what was focused below it otherwise keeps getting the keys, esc too.
- Markdown pictures: `sort_pictures` asks for what the page needs, a worker decodes (`Pictures` in `mac_ui.m`), `main.blood` uploads,
  then the page is laid out again. Mermaid runs in a hidden `WKWebView` (no network, no page scripts): start a script only once the page
  has loaded, and give it back its 1200 pt width first (Gantt fills it). Never draw a bitmap into a `CGContext` there: CoreGraphics
  keeps a converted copy (100 MB a page); `vImage` doesn't. `forget` hands buffer pages back before they are freed.
- `Fs.write` creates new files owner-only (0600); use `make_file`.
- `--shot out.png` plus `--repo --select --open --panel --theme --term --hover row:0 --picker files|branches|picture --scroll …` puts the window in a given state for a picture.
  Without `--shot`, `--repo`/`--open` work in the normal window; `--glide` scrolls it by itself for `swift/bench/load.sh`. A pass through
  the window loop is not a drawn frame: count frames with `MacUi.shown`.
- Git is always the `git` CLI. Pull is `--ff-only` and push never forces; surface git's error.
- Tests must not touch user state: temp git repos only.
- The app is called Sightline but keeps the bundle id `io.github.farhancdr.sightline.blood` and its own settings, so it can sit next to the SwiftUI one.
- DMG: Finder's layout pass deletes `.VolumeIcon.icns`, so the volume icon is applied after it; layout failure is non-fatal for CI.
  Stage it outside `src/`: Blood refuses to run in a folder that holds a link.
- **SVG text:** macOS's SVG renderer ignores font-weight/letter-spacing/tspan colors; `render-assets.swift`
  strips `<text>` and draws it with the system font.
- Commits: short imperative subject. Releases are automatic; bump `CFBundleShortVersionString` in `Resources/Info.plist` only to
  start a new major/minor series (CI bumps the patch from the latest tag).
