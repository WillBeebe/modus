# Modus

*mo·dus* (Lat. “mode, measure, restraint”) — a lightweight macOS menu bar utility for switching external display resolutions, HiDPI scaling, and refresh cadence to keep GPU load and fan noise in measure, with its preset catalog, thermal/bandwidth classification, state transitions, and AppKit `NSMenu` compiled from checked [Fari 4](https://github.com/WillBeebe/fari) sources via `faric swift`.

Part of the [Catena](https://github.com/WillBeebe/catena) ecosystem · Apache-2.0.

## Architecture

- [`fari/app_state.fari`](fari/app_state.fari) → `FariAppStateGen.swift` — Curated display preset catalog, refresh/pixel-throughput classification, status bar icon policy, and quiet-preset selection rules.
- [`fari/menu.fari`](fari/menu.fari) → `FariMenuGen.swift` — Checked status bar `NSMenu` surface and state machine rendered via `FariMenu.buildNSMenu`.
- [`tools/farisync/`](tools/farisync/) — Pure Go tool to regenerate and verify byte-for-byte parity with `faric swift` (zero Python).
- [`main.swift`](main.swift) — Thin AppKit/CoreGraphics menu bar host (`Swift 6`, zero third-party dependencies).

## Build & Verify

```zsh
make fari-check
make test
./build.sh
```

`./build.sh` installs `~/Applications/Modus.app` (ad-hoc codesigned). Pass a custom `.app` destination as `$1` for isolated builds.
