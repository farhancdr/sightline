### Install
Needs Apple Silicon and macOS 15 or later.

1. Open the `.dmg` and drag **Sightline** to Applications.
2. The app isn't notarized yet, so macOS blocks the first launch. Allow it once via
   **System Settings → Privacy & Security → Open Anyway**, or run:
   ```
   xattr -dr com.apple.quarantine /Applications/Sightline.app
   ```

Up to v0.2.11 the app was called "Sightline Blood": delete that one. Your settings carry over.

Built with [Blood](https://github.com/anomalyco/blood). The earlier SwiftUI version (Intel, macOS 14) was last released as
[v0.2.9](https://github.com/farhancdr/sightline/releases/tag/v0.2.9); its code is in `swift/`.
