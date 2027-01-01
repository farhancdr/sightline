# Sightline

Native macOS app for reviewing what AI agents changed across a workspace of many nested git repos: repo discovery with live
status, side-by-side/inline diffs, staging and commit, ⌘P across repos, `path:line` references, file explorer + editor,
Markdown preview, pictures, PDFs and CSV tables, and one terminal per repo. Written in [Blood](https://github.com/anomalyco/blood) (pre-alpha, 0.0.28).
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
src/                 the package: folders only sort the files, everything is one namespace (`sightline`), so names, test
                     helpers included, must be unique. Tests sit next to what they test, as `*_tests.blood`.
  main.blood         reads the options and settings, starts the loop;  package.blood  dependencies, C symbols
  app/               the App value (one window's state) and what changes it: app, messages (Msg/Job/Done), update, receive,
                     then a file a topic: repos changes review history picker folders questions panels open_files tabs navigation tree blame settings
  window/            desk (all windows), loop, tend (between two frames), menus, options (--shot …), mac_ui (the C side's signatures)
  views/             drawing: view (the whole window), theme, rows, parts, code_text and a *_view a panel
  git/ diff/ search/ editor/ markdown/ terminal/ viewer/   one feature each, without drawing (but the terminal and the Markdown page)
  work/              worker (runs Jobs), wake (answer queue, folder watcher)
  native/mac_ui.m    title bar, menu bar, toolbar, Mermaid web view, picture decoding
  bench/             the Blood half of swift/bench
Resources/           Info.plist (version floor), icons, DMG background, Vendor/mermaid.min.js
.github/workflows/release.yml   push to main (app paths) → test, DMG, next patch release; pins the Blood version + checksum
```

## Rules and gotchas

- One `App` value a window: `app/` changes it from `Msg`s, `views/` draws it, `work/worker.blood`
  does git and disk work and answers with `Done`. Answers can be late: check they still match what is on screen.
- Don't leave repeating timers armed. One 700 ms timer kept idle memory at 185 MB instead of 67 (every tick redraws).
- Jobs queue in `App.outbox`; `flush` sends them. Queue work outside the message handler and you must `flush` too, or it
  waits for the next message (up to the 30 s refresh). `make smoke` catches this at launch; unit tests don't.
- Several windows, one process: `Desk` holds a `Win` (with its `App`) each. Messages, jobs and answers carry the window's number
  (`WinMsg`, `Task`, `Reply`; 0 is all of them). `.Quit` and `.NewWindow` are done by `Desk`, the rest by the window's `App`.
  Theme, vim, blame, editor and review marks are shared (`Settings.adopt`); folder, panels and widths are each window's own.
- The library prepares the next frame while it handles a message, so what `tend` changes after that (terminal output) needs
  `r.invalidate(id)`; `wake_now` alone left the last typed letter hidden until the next event. The open repo's shell starts before its
  terminal is shown (`start_early`, one unused shell at most; not with `--shot`/`--ready`).
- A `priv fn Type.method` is private to its *file* (a plain `priv fn` is not): make it `pub` when another file needs it.
- The menu bar, toolbar and right-click menus are one table in `menus.blood` (`shortcuts` reads its keys from it too);
  `mac_ui.m` draws them and queues what was clicked. Add an item there, not in Objective-C. ⌘ shortcuts reach the menu first:
  ⌘⏎ in the ⌃R list arrives as `.Commit`. ⌃R itself is only in `shortcuts`, so that the shell and Vim keep theirs.
- Blood's windows hide the title bar under the content: buttons cover it and double-click does nothing. `mac_ui.m` restores
  the normal one, and removes Blood's own "Close" item (its ⌘W closed the window instead of a tab). `--shot` pictures show only the content, never the title bar: check window changes in the real window.
- While a question (`overlay == .Ask`) is open, keys reach only its own buttons: give one the keyboard with `Focus.Answer`.
- A list or question over the window (`shade`) keeps keys from `shortcuts`: say esc again inside it with `v.key(.Escape, …)`.
- Column widths live in `Settings` (`side_w`, `panel_w`), each with a `GRIP` wide edge after it; `SIDE_W`/`PANEL_W` are only the defaults.
- Colors: views name a color by its GitHub Dark value (`rgb(l, MUTED)`), and `l: Skin` turns it into the theme's (`views/skins.blood`). A new theme is
  one row in `SKINS` and one in `SKIN_COLORS`; a new color needs a role in `role_of` and its light value in `light_of`, else themes show it as is.
- Drawing: `v.paint_rect`/`paint_text` come before a node's children, a node takes one `on_input`, and `v.stack` lays children over
  each other. An overlay needs its own `Focus` (as `Zoom`): what was focused below it otherwise keeps getting the keys, esc too.
- Markdown pictures: `sort_pictures` asks for what the page needs, a worker decodes (`Pictures` in `mac_ui.m`), `window/tend.blood` uploads,
  then the page is laid out again. Mermaid runs in a hidden `WKWebView` (no network, no page scripts): start a script only once the page
  has loaded, and give it back its 1200 pt width first (Gantt fills it). Never draw a bitmap into a `CGContext` there: CoreGraphics
  keeps a converted copy (100 MB a page); `vImage` doesn't. `forget` hands buffer pages back before they are freed.
- `look_of(path)` (`viewer/looks.blood`) says how a file opens. Pictures and PDFs are never read as text (the worker answers `.ReadRaw` with size and
  date) and are laid out as an `MdPage`, so they load, scroll and zoom like the pictures of a Markdown page; only PDF pages near the view are decoded.
  A table keeps where its records start and reads the cells on screen from the text. SVG and CSV switch to their source (`Settings.source`).
- `Fs.write` creates new files owner-only (0600); use `make_file`.
- `--shot out.png` plus `--repo --select --open --panel --theme --term --hover row:0 --history --by NAME --picker files|branches|folders|authors|picture --scroll …` puts the window in a given state for a picture.
  Without `--shot`, `--repo`/`--open` work in the normal window; `--glide` scrolls it by itself for `swift/bench/load.sh`. A pass through
  the window loop is not a drawn frame: count frames with `MacUi.shown`.
- Git is always the `git` CLI. Pull is `--ff-only` and push never forces; surface git's error.
- Tests must not touch user state: temp git repos only.
- Tests are small: one rule each, on an `App` value and `Msg`s, in the `*_tests.blood` of that topic. Blood runs them side by side and
  keeps the results of those a change can't affect. Git, disk and drawing only where they are what is tested.
- The app is called Sightline but keeps the bundle id `io.github.farhancdr.sightline.blood` and its own settings, so it can sit next to the SwiftUI one.
- DMG: Finder's layout pass deletes `.VolumeIcon.icns`, so the volume icon is applied after it; layout failure is non-fatal for CI.
  Stage it outside `src/`: Blood refuses to run in a folder that holds a link.
- **SVG text:** macOS's SVG renderer ignores font-weight/letter-spacing/tspan colors; `render-assets.swift`
  strips `<text>` and draws it with the system font.
- Commits: short imperative subject. Releases are automatic; bump `CFBundleShortVersionString` in `Resources/Info.plist` only to
  start a new major/minor series (CI bumps the patch from the latest tag).
