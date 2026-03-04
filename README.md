# F3 Tracer

A native macOS GUI for [f3 (Fight Flash Fraud)](https://github.com/AltraMayor/f3) — test SD cards and flash drives for fakes, errors, and bad sectors.

## What it does

Wraps `f3write` and `f3read` in a SwiftUI interface with:

- **Drag-and-drop** a mounted volume or pick from detected drives
- **Real-time progress** with animated aqua-style progress bar
- **Live log output** showing every file write/read as it happens
- **Results summary** — pass/fail verdict, data OK/lost, read/write speeds, bad sector log
- **Multi-tab** — test multiple cards simultaneously with separate card readers
- **Stoppable** — cancel at any time with partial results preserved

## Requirements

- macOS 14 (Sonoma) or later
- [f3](https://github.com/AltraMayor/f3) installed:
  ```
  brew install f3
  ```

## Build

Open `F3SDTester.xcodeproj` in Xcode 15+ and build (⌘B), or from terminal:

```
xcodebuild -project F3SDTester.xcodeproj -scheme "F3 Tracer" -configuration Release
```

## Usage

1. Insert an SD card
2. Drag the volume onto the drop zone (or select it from the volume buttons)
3. Click **Start Full Test**
4. Wait for write + read phases to complete
5. Review results — check for bad sectors and data loss

> **Warning:** `f3write` fills the card with test files. Back up any data on the card first.

## Credits

Created by **Trace Dominguez** with **Claude Code**

Powered by **f3** by Michel Machado ([GPLv3](https://github.com/AltraMayor/f3/blob/master/LICENSE))

## License

MIT — see [LICENSE](LICENSE)

See [ACKNOWLEDGMENTS.md](ACKNOWLEDGMENTS.md) for third-party credits.
