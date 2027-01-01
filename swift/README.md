# Sightline in SwiftUI

The first version of Sightline (SwiftUI + AppKit). The app is now built with [Blood](https://github.com/anomalyco/blood),
in [`src/`](../src); this version stays here to compare against and is no longer released. The last release with a
download of it is [v0.2.9](https://github.com/farhancdr/sightline/releases/tag/v0.2.9): Apple Silicon or Intel, macOS 14 or later.

```bash
make run        # debug build and launch
make test       # unit tests
make app        # release .app for this Mac: build/Sightline.app
make universal  # Apple Silicon + Intel .app
make dmg        # universal DMG
make install    # "/Applications/Sightline SwiftUI.app", next to the main app
make bench      # both versions on the same inputs: BENCHMARK.md
make bench-load # both whole apps on a big project and a Mermaid document

SIGHTLINE_ROOT=~/path/to/your/workspace swift test --filter LiveRootTests   # smoke test on a real workspace
```

Needs Xcode 26+ (Swift 6.2 toolchain); the package builds in Swift 5 language mode.

How the two compare: [BENCHMARK.md](BENCHMARK.md).

Uses [SwiftTerm](https://github.com/migueldeicaza/SwiftTerm) (MIT) and
[swift-markdown](https://github.com/swiftlang/swift-markdown) (Apache 2.0).
