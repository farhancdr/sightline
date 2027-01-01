# Sightline

![Sightline](Resources/Design/banner.png)

**A clear line of sight into every repo your AI agents touch.**

Sightline is a small, native macOS app for *reviewing* code changes across a workspace made of many git
repos. Point it at a root folder and it finds every nested repo, shows what changed in each one,
lets you read the diffs, stage and commit, jump to any file in any repo, and gives every repo its own
terminal.

It isn't an IDE, and that's on purpose.

## Why I built this

Most of my code is now written by AI agents. My job has shifted from *writing* code to **checking what
the agent did and verifying it**. My workspace is one big root folder with dozens of independent git repos
inside it (services, libraries, apps), and agents happily make changes across many of them at once.

The tools I had didn't fit that workflow:

- **VS Code got slow on the big root.** With a huge multi-repo folder open and agents changing files
  across many repos, VS Code became very laggy and sometimes closed on its own. I didn't need
  extensions, language servers or IntelliSense to *review* changes. I needed something that stays fast.
- **Terminal file explorers stop at one repo.** Tools like Warp have a file explorer, but I couldn't
  search file names across *all* the repos under the root I was working in.
- **GitHub Desktop is one repo at a time, and doesn't speak "AI context".** When you work with an agent
  you constantly hand it precise context: *this file, these lines*. I wanted to copy
  `services/api/src/routes/users.ts:120-148` in one keystroke and paste it straight into the agent.

So Sightline does just those things, quickly.

## What it does

**Made for multi-repo workspaces**
- Scans a root folder and finds every nested git repo (plain nested repos, not only submodules).
- A sidebar with every repo, its branch, ahead/behind counts and number of changed files, all live.
  One click filters it down to **only the repos with changes or unpushed commits**.
- Changes made by an agent or in a terminal show up immediately (FSEvents watcher, no polling, no manual refresh).
- **⌘P: Go to File in the selected repo or across every repo** (tabs; Tab switches), fuzzy-matched (≈15k files indexed in ~0.2 s via `git ls-files`).
- **⇧⌘F: search inside files**, like VS Code: match case, whole word, regex, files to include/exclude
  (`node_modules` and `dist` excluded by default). Searches the selected repo, or switch to **All repos**
  (~0.5 s across 50 repos). Results are grouped by file with highlighted matches.
- **⌘-click any name** (function, class, variable) to search its repo for it: exact case, whole word, in files
  of the same language (a `.ts` file searches `*.ts, *.tsx, …`). A lightweight "find usages" with no language server.
- **⌥- / ⌥=: go back / forward** through the places you jumped from (search results, ⌘P, the explorer).
- **Several windows** (⇧⌘N): a new one opens the same folder, ready for another repo; ⌘O gives it another folder.
- **⌃R: recent folders**: ⏎ opens one here, ⌘⏎ (or ⌘-click) in a new window. A folder that is already open comes to the front.
- **⌘T: jump to a repo**, sorted by folder, most recently opened, most opened, or most local changes.

**Made for reviewing AI changes**
- VS Code-style **diff viewer**: side-by-side or inline, whole-file context, syntax highlighting,
  changed-character highlights, aligned filler rows, ↑/↓ to jump between changes, and an
  **overview strip** that shows where in the file the changes are.
- **⇧⌘C copies `path:line` or `path:from-to`** (relative to the workspace root) for the caret or selection,
  in the editor or the diff. Hover a line number for a one-click copy button. Paste it straight into
  Claude Code, Cursor, Codex or any other agent.
- **Mark files as reviewed** (like GitHub's "Viewed"). A mark only holds while the file is unchanged: if the
  agent touches it again, it's back to unreviewed. Marking moves you to the next unreviewed file.
- **Line blame, GitLens style**: the current line shows who last changed it, when, and the commit subject.
  Click it to open that commit.
- **History**: every repo's commits with branch/tag labels and an "unpushed" badge, the full message, the files
  each commit changed, and a whole-file diff per file. This is how you review what the agent already committed.
  **Who changed what**: click "Everyone" over the commits and pick an author, or right-click a commit
  (*Only Commits by…*). It works for one file's history too.
  **History of one file or folder**: right-click it in the explorer or Changes list, or click the clock icon
  above an open file.
- Stage, unstage and discard per file or per section, then **Commit** or **Commit (No Verify)**. Git hooks
  run with your login-shell `PATH`, so husky/lint-staged find `node`/`npx` even when the app is opened from Finder.
- **Fetch, Pull (fast-forward only) and Push** (publishes new branches), plus branch switching.
- **Open in your editor**: opens the file's repo as the workspace, with the file at the exact line
  (VS Code, Cursor, Windsurf, Zed, Sublime Text, Xcode), or reveal in Finder.

**Just enough to fix things by hand**
- **Tabs** like VS Code, across repos (with an italic preview tab that the next file replaces until you edit or
  double-click it). File explorer with git status colors, new file / new folder (⌘N / ⌥⌘N or right-click), ⇧/⌘-click multi-select, ⌘⌫ to move to the Trash, drag and drop to move (drop from Finder to copy), and a plain-text editor with VS Code's everyday keys: find/replace, go to
  line, toggle comment, move/copy/delete lines, indent/outdent, select line, auto-indent, ⌘S.
- **Vim mode** (View → Vim Mode): Normal / Insert / Visual / Visual-line, counts, `d c y > < gu gU` with motions
  (`w b e 0 ^ $ gg G f t ; , % { } n N`) and text objects (`iw aw i" a" i( a{ ip`…), `x X s S r J p P o O ~`,
  `u` / `⌃r`, `.`, `/ ? * #`, `:w :q :wq :x ZZ :<line> :s :%s`, `⌃d ⌃u`, `⌃o ⌃i` (back / forward) and
  `gd` (search the repo for the word). The mode shows in the file header.
- **Markdown preview** (⇧⌘V, or the eye icon): GitHub-styled, with highlighted code blocks and
  **Mermaid diagrams rendered as pictures**. Handy for the plans and design notes agents write; it refreshes when
  the agent edits the file. **Click a task checkbox** (`- [ ]`) to tick it off: the file is updated and saved
  (⌘Z undoes it).
- **Pictures, PDFs and tables** open in place: PNG, JPG, SVG, GIF, WebP, HEIC, TIFF and icons (click to zoom), PDFs with
  all their pages, and CSV/TSV as a table with a fixed header (arrow keys move, ⌘C copies a cell). ⇧⌘V or the eye icon
  switches an SVG or CSV to its source, where you can edit it.
- **One terminal per repo**, already `cd`'d into it and kept alive while you switch repos (⌘J to toggle,
  ⌥J to kill and relaunch). GPU (Metal) rendering, and your Nerd Font is picked up
  automatically so prompt icons render. Terminal colors stay dark by default (View → Terminal Colors).

**Light**
- Native, a download of a few MB, no Electron, no extensions, no language servers, no indexing of `node_modules`.
- **14 color themes** (View → Theme, or the toolbar): GitHub, One, Solarized, Catppuccin and Gruvbox in light and dark,
  plus Rosé Pine Dawn, Dracula, Nord and Tokyo Night. Pick one for light and one for dark; *System* follows macOS between
  them. Code, diffs, Markdown and the terminal follow.

## Screenshots

<picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/diff-dark.png"><img alt="A side-by-side diff" src="docs/images/diff-light.png"></picture>

| | |
|---|---|
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/editor-dark.png"><img alt="Editor with file tree and line blame" src="docs/images/editor-light.png"></picture><br>**Editor**: syntax colors, line blame, Vim mode, several cursors | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/terminal-dark.png"><img alt="Inline diff above a terminal" src="docs/images/terminal-light.png"></picture><br>**Terminal** per repo, under an inline diff |
| <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/search-dark.png"><img alt="Search results next to the editor" src="docs/images/search-light.png"></picture><br>**Search** in files, in one repo or all of them | <picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/markdown-dark.png"><img alt="Markdown preview with task checkboxes" src="docs/images/markdown-light.png"></picture><br>**Markdown preview** with clickable tasks |

## Install

Download `Sightline-x.y.z.dmg` from [Releases](https://github.com/farhancdr/sightline/releases/latest), open it and
drag the app to Applications. It needs Apple Silicon and macOS 15 or later.

Builds aren't notarized yet, so the first time you open a downloaded build, macOS blocks it. Allow it once
via **System Settings → Privacy & Security → Open Anyway**, or run
`xattr -dr com.apple.quarantine /Applications/Sightline.app`. Builds you make locally aren't affected.

Every push to `main` that changes the app publishes a new release automatically
([workflow](.github/workflows/release.yml)).

**Not there yet:** dragging files between Finder and the file explorer (moving inside it works), and an Intel build.

## Shortcuts

| Key | Action |
|---|---|
| ⌘P | Go to file (Tab switches between this repo and all repos) |
| ⇧⌘N | New window (⌘` switches between windows) |
| ⌘N / ⌥⌘N | New file / new folder (in the selected explorer folder; `a/b/c.ts` creates folders too) |
| ⌘⌫ (file explorer) | Move the selected files/folders to the Trash (asks first) |
| ⌘T | Find repo (⏎ opens the top match, ⎋ clears) |
| ⇧⌘F | Search in files across all repos (Aa / ab / .* toggles) |
| ⌥- / ⌥= | Go back / forward |
| ⇧⌘C | Copy `path:line` / `path:from-to` for the caret or selection |
| ⌘B | Show / hide the repo sidebar |
| ⇧⌘B | Show / hide the Changes/Files panel |
| ⌘J | Show / hide the terminal |
| ⌥J | Kill the repo's terminal and start a fresh one |
| ⌃` | Focus the terminal |
| ⌘⏎ | Commit |
| ⌘1 / ⌘2 / ⌘3 | Changes / Files / History |
| ⌥⌘V | Toggle "reviewed" for the selected file |
| ⇧⌘E | Open the file's repo in your editor, at the file and caret line |
| ⌘-click | Search the repo for that name (exact case, whole word, same language) |
| ⌥⌘R | Reveal in Finder |
| ⇧⌘L / ⌥⌘P | Pull / Push (⇧⌘L is "all occurrences" while the editor has focus) |
| ⌘S | Save file |
| ⌘W / ⇧⌘W | Close the tab (or diff) / close the window |
| ⌥⌘→ / ⌥⌘← (⌃Tab also goes to the next) | Next / previous tab |
| ⌘F, ⌥⌘F, ⌘G, ⇧⌘G, ⌘E | Find, replace, next, previous, use selection for find |
| ⌃G | Go to line (`120` or `120:5`) |
| ⌘/ | Toggle line comment |
| ⌥↑ / ⌥↓ | Move line(s) up / down |
| ⇧⌥↑ / ⇧⌥↓ | Copy line(s) up / down |
| ⇧⌘K | Delete line(s) |
| ⌘] / ⌘[ (or Tab / ⇧Tab on a selection) | Indent / outdent |
| ⌘L | Select line (repeat to extend) |
| ⌘D | Select the word, then add the next occurrence as another cursor |
| ⇧⌘L (in the editor) | A cursor on every occurrence of the selection or word |
| ⌥-click / ⌥-drag | Add or remove a cursor / column selection |
| ⌥⌘↑ / ⌥⌘↓ | Add a cursor on the line above / below |
| Esc | Back to a single cursor |
| ⇧⌘V | Preview ↔ source (Markdown, SVG, CSV) |
| ⌘F | Find in file |
| ⇧⌘T | Cycle theme (System → Light → Dark) |
| ⌘O | Open a root folder |
| ⌃R | Recent folders (⏎ opens here, ⌘⏎ in a new window). The terminal and Vim mode keep ⌃R for themselves |
| ⌘R | Refresh all repos |
| ⇧⌘R | Rescan for repos |

## Development

You need [Blood](https://github.com/anomalyco/blood) 0.0.28.

```bash
make run ROOT=~/some/workspace   # build and open a folder
make test                        # type check and unit tests
make smoke                       # opens the built app; fails if loading takes over 3 s
make app                         # build/Sightline.app
make install                     # the same, into /Applications
make dmg                         # DMG with a drag-to-Applications window (macOS may ask once to let it use Finder)
make pictures                    # retakes this page's pictures on a made-up workspace
```

```
src/              the app, in Blood, a folder a feature; native/mac_ui.m draws the parts macOS owns (menu bar, toolbar, Mermaid's web view)
Resources/        Info.plist, icons, DMG background, Mermaid, Design/ sources
scripts/          DMG layout, pictures, asset rendering, next release version
docs/images/      the pictures above
swift/            the first version, in SwiftUI, and how the two compare
```

`scripts/next-version.sh` prints the version the next release gets. To start a new major or minor series, change
`CFBundleShortVersionString` in `Resources/Info.plist`.

### Design notes

- Sightline shells out to your `git` CLI, so hooks, credentials and config behave exactly like in a terminal.
- Status and diff reads run with `GIT_OPTIONAL_LOCKS=0`, so Sightline never writes `.git/index` itself and never
  triggers its own file watcher.
- `git fetch` runs with `ssh -o BatchMode=yes` (unless `GIT_SSH_COMMAND` is set), so a passphrase prompt fails
  fast instead of hanging.
- Syntax highlighting is a small hand-written scanner, not a parser: fast, with no dependencies, and good enough
  for reviewing.

## Third-party

- [Blood](https://github.com/anomalyco/blood) and its UI, terminal, Markdown and syntax packages
- [Mermaid](https://mermaid.js.org) (MIT): diagrams in the Markdown preview, bundled at
  `Resources/Vendor/mermaid.min.js` ([license](Resources/Vendor/MERMAID-LICENSE)); update with
  `scripts/update-mermaid.sh <version>`

## Contributing

Issues and pull requests are welcome. Please run `make test` before opening a PR.

## License

[MIT](LICENSE) © Farhan Sadek
