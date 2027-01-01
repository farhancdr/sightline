# Sightline in SwiftUI

The first version, kept to compare with the Blood app in `../src` (see `BENCHMARK.md`); not released any more. Run commands from
this folder. Icons, Mermaid and DMG scripts are shared: `../Resources`, `../scripts`.

Native macOS app (SwiftUI + AppKit, SwiftPM, macOS 14+) for reviewing what AI agents changed across a
workspace of many nested git repos: repo discovery with live status, side-by-side/inline diffs, staging and
commit, ⌘P file search across repos, `path:line` references, file explorer + plain-text editor, branch
switching, and one terminal per repo. User-facing docs: `README.md`.

## Commands

```bash
make run          # debug build + launch (swift run)
make test         # swift test (all unit tests; LiveRootTests skips without SIGHTLINE_ROOT)
make app          # release .app for this Mac's arch → build/Sightline.app
make universal    # arm64 + x86_64 .app (built per arch, merged with lipo)
make dmg          # universal DMG with the drag-to-Applications window → build/Sightline-<version>.dmg
make install      # build/Sightline.app → "/Applications/Sightline SwiftUI.app"
SIGHTLINE_ROOT=~/some/workspace swift test --filter LiveRootTests   # smoke test on a real multi-repo root
```

Run `make test` after every change. Build warnings in `Sources/` should stay at zero.

## Layout

```
Sources/Sightline/
  App/SightlineApp.swift   entry, menu commands + shortcuts, AppDelegate (activation, theme, quit prompt)
  Git/                     Git.swift (Process wrapper), GitCommands.swift (status/diff/branches/stage/commit/
                           ls-files + porcelain v2 parser), DiffDocument.swift (diff → aligned rows), Models.swift
  Store/                   AppStore.swift (@Observable @MainActor singleton: all app state), RepoScanner,
                           FileWatcher (FSEvents), ExplorerModel (lazy tree), FileIndex (⌘P fuzzy search)
  Editor/                  EditorSession/EditorController (NSTextView editor), LineNumberRuler,
                           SyntaxHighlighter + Language (hand-written scanner, no parser)
  Terminal/                TerminalManager (one SwiftTerm LocalProcessTerminalView per repo)
  Views/                   SwiftUI views + AppKit-backed views (DiffTextView.swift holds the diff columns,
                           gutter, overview ruler)
  Support/Palette.swift    GitHub Primer light/dark colors (UI, git status, diff, terminal)
Tests/SightlineTests/      XCTest; LiveRootTests is opt-in via SIGHTLINE_ROOT
Resources/                 Info.plist, welcome SVGs
```

## Conventions

- Toolchain: Swift 6.2+ (swift-markdown 0.9 needs tools 6.2; CI uses the latest Xcode on macos-latest).
- Swift 5 language mode (`swift-tools-version:5.10`) on a Swift 6 toolchain. SwiftTerm's delegates aren't
  Sendable-annotated; don't switch to Swift 6 mode casually.
- No resources in the SwiftPM target: the generated `Bundle.module` accessor `fatalError`s inside a packaged
  .app. App resources are copied into `Contents/Resources` by the Makefile (`APP_RES`) and loaded via
  `Bundle.main`, with a fallback for `swift run`.
- Git is always the `git` CLI (hooks/credentials/config behave like the terminal), never libgit2.
- Colors come from `Palette` / `Color.gh*`, never hardcoded system colors.
- Persisted preferences live in `UserDefaults` (bundle id `io.github.farhancdr.sightline`).
- Pull is `--ff-only` and push never forces; surface git's error instead of merging/rebasing for the user.
- Commits: short imperative subject.

## Gotchas (learned the hard way)

- **Git process I/O:** drain stdout and stderr concurrently (`Git.run`), or big diffs/fetches deadlock.
  Reads run with `GIT_OPTIONAL_LOCKS=0` so status/diff never write `.git/index` and re-trigger the watcher.
- **PATH:** GUI apps get a minimal PATH. `Git.loginShellPath` (from `$SHELL -ilc`) is used for git so hooks
  (husky → node/npx via nvm) work when launched from Finder. Resolve the git binary explicitly.
- **FileWatcher relevance:** inside `.git/` only HEAD, index, refs, packed-refs and *_HEAD matter; ignore
  objects/, logs/, `*.lock`, node_modules, .build. `isRelevant` matches raw UTF-8, not
  `String.contains`/`range(of:)`: FSEvents delivers whole batches on the main queue before the debounce,
  and Foundation's locale-aware search costs 6.0µs per path against 0.19µs byte-wise (10k paths: 60ms of
  blocked main thread vs 2ms). `FileWatcherRelevanceTests` pins it to the old implementation — mind that
  `split(separator:)` drops empty components, so `//.git//HEAD` is HEAD.
- **Terminals:** keep every terminal view in the container and toggle `isHidden`; removing views zeroes their
  size and sends SIGWINCH storms. Don't `makeFirstResponder` on repo switch (steals sidebar arrow keys).
  Interactive zsh ignores SIGTERM: send SIGHUP after `terminate()`.
  SwiftTerm's `mouseDown` never takes focus; terminals are `FocusingTerminalView` (makes itself first responder on click).
  Keep `ansi256PaletteStrategy = .xterm`: SwiftTerm's default (`.base16Lab`) derives colors 16–255 from the
  16-color palette, so on the light theme fixed prompt colors (p10k 236/31/76/178) become dark-on-dark.
- **SwiftUI TextField + `.onKeyPress` in an overlay** stopped updating its binding after the first keystroke.
  The ⌘P palette uses `PaletteSearchField` (NSTextField + delegate commands) instead.
- **Tabs:** one bar across repos. `TabList` (pure, tested) holds order / active / preview; `AppStore.tabSessions`
  holds the loaded `EditorSession`s and `editor` is the active one. The active tab always belongs to the
  selected repo: activating another repo's tab selects that repo; selecting a repo restores
  `lastActiveTab[repo]`; closing prefers the nearest tab of the same repo;
  ⌘W then moves on to other repos' tabs, so repeating it empties the bar (✕ stays in the repo). Unsaved edits live in their tab,
  so only closing it, quitting or opening another root asks to save. Preview rule: `path == preview &&
  !isDirty`; the next preview open replaces it in place (⌘P and new files open pinned).
  Tabs are `Button`s, and the tab bar's ScrollView sits in a VStack below a 1pt spacer: touching the pane's top
  edge, SwiftUI stretched it under the toolbar and its clickable content ended up behind the toolbar (tabs drawn
  but unclickable). `TabClickInWindowTests` clicks the tabs with real mouse events in the full layout.
- **Selected-row colors:** `backgroundProminence` stays `.standard` on sidebar-style lists even when the row
  is drawn with the accent fill. Each list keeps `@FocusState listFocused` (`.focused` on the List) and rows
  use `.rowHighlight(selected:listFocused:)`; row views read `\.rowHighlight` (`.none/.gray/.accent`) and color
  via `onSelection(_:)` / `Color.ghSecondary(_:)`.
- **Menu shortcuts:** don't put `.disabled(...)` on Commands that depend on `@Observable` state; menus may not
  re-evaluate. Make the action a no-op instead.
- **Text views:** TextKit 1 (`NSTextView(frame:textContainer:)`) with a 1e7-wide container for horizontal
  scrolling. Full-width line backgrounds are drawn in `DiffLayoutManager.drawBackground` using the text
  view's width (not the visible width, or fills end mid-screen when scrolled).
- **Diff geometry:** every diff row is exactly `DiffStyle.rowHeight` tall and layout is contiguous, so row ↔ y is
  arithmetic (`DiffColumn.y(ofRow:)`, `contentHeight`) and the overview's marks and visible box share one scale
  (`DiffOverviewRuler.Geometry`). Don't turn on `allowsNonContiguousLayout`: it *estimates* the document height (40%
  off on a 1,400-line file). The gutter overlays the clip view: the leftmost scroll x is `-contentInsets.left`, not 0.
- **Diff parsing:** `DiffParser` splits bytes, not Characters: `"\r\n"` is one Character, so CRLF files never split and
  showed no changes. Over the row limit, unchanged stretches are folded (never cut the tail: it hides changes).
  `git diff --no-index` exits 1 for errors too; empty stdout means an error. Commands given file names use `--literal-pathspecs`:
  `[id].tsx` is otherwise a glob matching `i.tsx`.
- **Diff alignment:** both columns always have the same row count (fillers); per-row file line numbers live in
  `DiffSide.numbers` and drive `path:line` copying.
- **DMG:** Finder's layout pass deletes `.VolumeIcon.icns` and clears the custom-icon flag, so the volume icon
  is applied after it. Stage the DMG under `/tmp/sightline-dmg` because `.DS_Store` stores a bookmark to
  the image it was laid out in (it would embed the checkout path). Layout failure is non-fatal for CI.
- **Release builds:** `RELEASE_FLAGS` remaps source paths (`-Xswiftc -file-prefix-map -Xswiftc …`, two
  tokens) and `strip -S -x` removes debug maps, so binaries don't embed local absolute paths.
  The combined `--arch arm64 --arch x86_64` build fails; build each arch and `lipo`.
- **Markdown preview:** `MarkdownRenderer` walks the swift-markdown AST itself. swift-markdown's `HTMLFormatter`
  does not HTML-escape text or code, so never use it. The WKWebView runs with page JavaScript disabled; live
  updates replace `#content` via `evaluateJavaScript(… contentWorld: .defaultClient)` to keep scroll position. The update
  script (`MarkdownPage.updateScript`) must end in a plain value: the async Mermaid call returns a Promise, which
  `evaluateJavaScript` rejects, and the fallback full reload jumped to the top.
  The preview replaces the editor (no split). Mermaid (`Resources/Vendor/mermaid.min.js`, copied into the .app
  via `APP_RES`) and its render routine are injected as `WKUserScript`s in `.defaultClient`, so diagrams render
  while page scripts stay disabled (`MermaidPreviewTests` checks both). `replaceText` posts
  `NSText.didChangeNotification` so disk reloads refresh the preview.
  Task checkboxes carry `data-line` (the item's source line); `TaskSupport`'s script (`.defaultClient`) posts clicks
  to a message handler registered in that world only, and `AppStore.toggleMarkdownTask` rewrites `[ ]`/`[x]` via
  `MarkdownTasks.edit` (which re-checks the line is a task, since raw HTML could fake the input), then saves unless
  the buffer already had unsaved edits.
- **Workspace search:** `WorkspaceSearch` runs `git grep -z -n --column -m 100` per repo (8 in parallel), twice:
  tracked files, then `--untracked` (merged, deduped by path), because `--untracked` alone skips *tracked* files
  inside gitignored folders. Default scope is the selected repo; default exclude is `node_modules, dist` (a plain
  name expands to `**/name` + `**/name/**`), `-P` for regex with a `-E` fallback; highlight ranges come from an equivalent `NSRegularExpression`
  (validated first). `-z` output is `path\0line\0col\0text`. Results cap at 2000 matches. The type is named
  `WorkspaceSearchOptions` because SwiftTerm exports a `SearchOptions`.
- **⌘-click:** `CodeTextView.mouseDown` (editor + diff columns) → `AppStore.searchSymbol`: Match Case + Whole Word,
  include = `languageGlobs(path)`. Word boundaries everywhere come from `CodeTextView.identifierRange`
  (AppKit's word selection treats `a.b` as one word).
- **Open in editor:** uses the CLI inside the editor's .app (`code <repo> -g file:line`, `zed <repo> file:line`)
  so the repo opens as the workspace; URL scheme / plain open is only a fallback.
- **Editor keys:** line commands live in `CodeTextView+Editing.swift` and go through `shouldChangeText`/
  `didChangeText` (undoable, re-highlighted). ⌘ shortcuts are menu items that `sendAction` to the first responder
  (no-op unless the editor has focus); ⌥↑/⌥↓ are handled in `keyDown` so the terminal keeps them. ⌘W closes the
  tab/diff, never the window (⇧⌘W does). Check new shortcuts for collisions:
  `grep -oE 'keyboardShortcut\("[^"]+"(, modifiers: [^)]*\))?' Sources/Sightline/App/SightlineApp.swift | sort | uniq -d`.
- **Multiple cursors:** `CodeTextView.cursors` (empty = one native selection) in `CodeTextView+MultiCursor.swift`.
  The native selection mirrors the primary cursor; the others are drawn in `drawBackground`/`draw` (no blink).
  Edits go through `applyCursorEdits` → `shouldChangeText(inRanges:)` (one undo step). Any selection or text
  change not made by that code (`applyingCursors == false`: click, undo, find, line commands, reload) collapses to
  one cursor, so stale positions can't survive. ⇧⌘L is caught in `performKeyEquivalent` only while the editor has
  focus (the menu keeps it for Pull). Off while Vim mode is on.
- **Vim mode:** `VimEngine` (Editor/VimEngine.swift) is attached to `CodeTextView.vim` when View → Vim Mode is
  on. Keys reach it from `keyDown` (and `performKeyEquivalent` for ⌃ keys, so Vim beats the menus); ⌘ keys never
  go to Vim. A pending operator owns all following keys (`handleOperatorPending`). Edits use `CodeTextView.replace`
  (undoable); `.` replays recorded keys plus a `.text` key for what was typed in Insert mode. Tests drive it with
  `vim.feed("…")` on a text view hosted in a window (undo needs a window).
- **Explorer file operations:** the List selection is a `Set` (`ExplorerModel.selection`; `selectedPath` is the
  focused row and resets it). A plain click opens/toggles as before; ⇧/⌘-click only selects (read from
  `NSApp.currentEvent`). ⌘⌫ is a local key monitor gated on `explorerListFocused` + a first-responder
  NSTableView: a menu shortcut would steal ⌘⌫ from the editor/terminal/text fields, and `.onKeyPress` never
  fires because the table view swallows the key. Rows drag with `.itemProvider` (the table's native drag), never
  `.onDrag`: that adds a SwiftUI gesture to every row and each click waited ~100 ms to select. A test window
  never becomes key, so the table ignores synthetic clicks; tests drive `explorerSelectionChanged(_:modifiers:)`.
  Drags carry one file URL; the rest of a multi-selection comes
  from `explorerDragPaths`. In-repo drops move (`ExplorerModel.transfer`), outside files are copied; moved
  tabs reopen at the new path, and unsaved edits block a move. Trash goes through injectable
  `confirmTrash`/`trashItem` so tests never block on the alert or touch the user's Trash.
- **Navigation:** jumps go through `AppStore.open(path:line:column:length:record:)`, which records the caret for
  ⌥-/⌥= and reveals the location once the file loads (`pendingReveal`).
- **Overlaying views:** don't put headers in `.safeAreaInset` over a List (rows scroll visibly underneath), and
  give draggable handles real layout width: AppKit-backed neighbours (editor, terminal) are drawn on top of any
  SwiftUI overlay that extends past its frame and take the mouse.
- **macOS 26+ (Liquid Glass):** the repo sidebar floats over the detail column, so any child wider than its
  fixed-width column spills left *under the sidebar* (the branch name vanished this way). The glass segmented
  control is much wider than before: `RepoPanel` uses its own `PanelTabs` strip, and the panel is `.clipped()`.
  Xcode 26+ no longer bundles the Metal toolchain SwiftTerm needs: `xcodebuild -downloadComponent MetalToolchain`.
- **Dividers:** use `VerticalRule` (theme border color); the system split divider is invisible on the dark sidebar.
- **No rubber-band in lists:** every list row carries `.noScrollBounce()` (`ScrollElasticity.swift`), which
  clears `NSScrollView.verticalScrollElasticity` so a list stops at its end like VS Code's. It has to sit on a
  *row*: a List's own `.background` is placed outside the scroll view, where `enclosingScrollView` is nil. And
  it cannot be a one-shot assignment — SwiftUI's `ListCoreScrollView` puts elasticity back to `.allowed` on
  every layout pass, so the view re-clamps it from `willStartLiveScroll` / `didLiveScroll`.
- **SVG text:** macOS's SVG renderer ignores font-weight/letter-spacing/tspan colors; `render-assets.swift`
  strips `<text>` and draws it with the system font.
- **Terminal:** colors default to Dark even in the light app theme (shell prompts like powerlevel10k are themed
  for dark terminals and SwiftTerm has no minimum-contrast option). Metal rendering is on by default; it needs
  `SwiftTerm_SwiftTerm.bundle` (Shaders.metal) in `Contents/Resources`, so it only works in the packaged app,
  not in `swift test`. Renderer choice is logged (`subsystem == "io.github.farhancdr.sightline"`): read it with
  `/usr/bin/log show` (in zsh, plain `log` is a shell builtin).
- **Tests must not touch user state:** use injected `NSPasteboard(name:)` and temp git repos.
- **stdin to git:** `Git.run(input:)` writes stdin on its own queue, concurrently with the stdout/stderr
  drains; writing it inline deadlocks once the input exceeds the pipe buffer.
- **Review marks:** a mark is `fileID → fingerprint` (staged: index blob id from porcelain `hI`; otherwise
  mtime+size). Fingerprints are recomputed on every `refresh()`, not only when the status changes: an agent
  re-editing an already-modified file leaves `git status` byte-identical.
- **Blame:** always `git blame --porcelain --contents - -- <path>` with the editor buffer on stdin, so unsaved
  edits don't misalign lines; details for a sha appear only on its first occurrence. Stale runs are dropped by a
  generation counter and the annotation is hidden while typing.
- **History:** log uses `%x1f`/`%x1e` separators (subjects can contain anything); a commit's files/diff are
  against its first parent (`<sha>^`), root commits via `diff-tree --root` / `show --root`. File/folder history
  is `log -- <path>` (`store.historyPath`, part of the history key; cleared on repo switch). No `--follow`: it
  breaks `--skip` paging.
