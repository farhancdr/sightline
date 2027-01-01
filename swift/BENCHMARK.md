# SwiftUI against Blood

<picture><source media="(prefers-color-scheme: dark)" srcset="bench/benchmark-dark.svg"><img alt="Load time, memory, search, CPU and GPU of both versions; the numbers are in the tables below" src="bench/benchmark-light.svg"></picture>

The same app written twice: the SwiftUI version in this folder, and the [Blood](https://github.com/anomalyco/blood) 0.0.28
version in [`src/`](../src). `make bench` in this folder first checks that both give the same results, then times them;
`make bench-load` times both whole apps.

Apple M3 Pro, macOS 27.2.1, 2026-12-31. Median ms. Both versions gave byte-identical results (214,866 lines).

| Operation | SwiftUI app | Blood | Faster |
|---|---:|---:|---:|
| Diff rows, medium | 0.96 | 0.13 | 7.1x |
| Diff rows + colors, medium * | 18.16 | 2.15 | 8.4x |
| Diff rows, large | 8.51 | 1.22 | 7.0x |
| Diff rows + colors, large * | 277.64 | 21.12 | 13.1x |
| Diff rows, huge | 51.06 | 7.30 | 7.0x |
| Diff rows + colors, huge * | 87.18 | 7.26 | 12.0x |
| Git status parse, 5,000 files | 8.24 | 0.53 | 15.5x |
| Git log parse, 5,000 commits | 26.13 | 1.01 | 25.8x |
| Quick open index, 50,000 files | 43.46 | 4.23 | 10.3x |
| Quick open search, name match | 7.40 | 3.06 | 2.4x |
| Quick open search, fuzzy | 6.78 | 2.63 | 2.6x |
| Find repos on disk, 48 repos | 42.64 | 17.67 | 2.4x |
| Git status of all 48 repos | 151.55 | 65.32 | 2.3x |
| Search in files, 61 repos, common word | 960.90 | 857.40 | 1.1x |
| Search in files, 61 repos, rare name | 902.02 | 851.30 | 1.1x |
| Search in files, 61 repos, no match | 897.92 | 856.07 | 1.0x |

\* Not the same work: Swift also builds the styled text its text views need, and the highlighters differ. Colors were
not part of the same-results check.

## Loading a big project and long Mermaid documents

From launch until the app, the git commands it runs and its web processes go quiet, timed from outside with the same clock
(2027-01-01, `bench/load.sh`). Median of five starts, slowest and fastest in brackets; memory includes the web processes.

| Made-up workspace | SwiftUI app | Blood |
|---|---:|---:|
| **Project**: 60 repos, the open one has 20,000 files and 1,500 changes | 1,512 ms (1,498-1,610) | **644 ms** (637-3,295) |
| CPU time | 4,191 ms | 2,040 ms |
| Memory, peak / after 15 s | 222 / 145 MB | 211 / 107 MB |
| **Document**: 24 Mermaid diagrams, 24 tables, 24 code blocks | **2,565 ms** (2,537-2,655) | 2,774 ms (2,749-3,392) |
| CPU time | 6,602 ms | 5,975 ms |
| Memory, peak / after 15 s | 861 / 404 MB | 831 / 406 MB |

| A real workspace | SwiftUI app | Blood |
|---|---:|---:|
| **Project**: 48 repos, the open one has 15 changes | 1,272 ms (1,191-1,277) | **529 ms** (429-551) |
| CPU time | 2,677 ms | 1,486 ms |
| Memory, peak / after 15 s | 208 / 109 MB | 211 / 104 MB |
| **Document**: 2 Mermaid diagrams | 1,827 ms (1,418-4,441) | **1,096 ms** (1,091-3,116) |
| CPU time | 3,670 ms | 1,778 ms |
| Memory, peak / after 15 s | 528 / 241 MB | 361 / 113 MB |

Blood loads projects 2.3-2.4x faster. With many diagrams there is no gain: Mermaid itself, in a web view, does most of the
work in both apps, and Blood then has to copy each finished picture into its own window. Some starts take seconds longer in
either app; the cause wasn't looked into.

## Scrolling: frames, CPU and GPU

Each app scrolls itself for 5 seconds, 40 points at every refresh of a 120 Hz screen (`ONLY=glide bench/load.sh`, medians of
five runs, 2027-01-01). macOS's window server does most of the drawing for SwiftUI and next to none for Blood, which draws on
the GPU itself, so the window server's share (on top of showing the same window standing still) is listed too.

| | SwiftUI app | Blood |
|---|---:|---:|
| **12,000-line diff**: frames a second | 120 | 120 |
| Late frames / slowest frame | 0.2% / 16.6 ms | 0.2% / 12.6 ms |
| CPU, app + window server (100% is one core) | 31 + 32 = 63% | **45 + 0 = 45%** |
| GPU, app + window server | **0 + 29 = 29%** | 35 + 1 = 36% |
| **12,000-line file**: frames a second | 120 | 120 |
| Late frames / slowest frame | 0% / 8.4 ms | 0.2% / 16.4 ms |
| CPU, app + window server | 14 + 31 = 45% | 37% * |
| GPU, app + window server | 0 + 28 = 28% | 23% * |

Both keep up with the screen, so this says what scrolling costs, not how fast either could go. Searching in files is about
equal because `git grep` does that work in both.

\* The app alone, from an earlier set of runs the same day: in the later set its window was covered, and macOS doesn't draw
covered windows. In the diff runs Blood's window server share was about zero.

## Size and idle

| Whole app, three starts each | SwiftUI app | Blood |
|---|---:|---:|
| Launch to window | 459-622 ms (first start after a build 1,128) | 228-241 ms (649) |
| Memory, idle | 66 MB | 67 MB (about 185 MB while it keeps redrawing) |
| CPU, idle | 0.05% | 0.05-0.06% |
| Executable | 4.8 MB | 5.8 MB |
| App on disk | 10.3 MB | 11 MB (3 MB of it is Mermaid) |

The terminal was off in both apps. A page with eight Mermaid diagrams takes the Blood app to about 250 MB while its tab is open
(diagrams are drawn by a hidden web view that is released after 10 s), and about 140 MB after closing it. Much of the parsing gap is probably design: the port works on bytes in shared buffers
where the Swift code works on `String`, so Swift could likely close part of it the same way.
