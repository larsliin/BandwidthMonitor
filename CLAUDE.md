# BandwidthMonitor ("Network Monitor")

A macOS menu bar utility (SwiftUI) that shows live network upload/download throughput, with a full monitoring window (overview, activity, interfaces, data usage, connections) and settings. Displayed name: **Network Monitor**.

## Layout

```
BandwidthMonitor.xcodeproj      Xcode project (folder-reference based: new files under Sources/ are picked up automatically)
Sources/
  App/         @main entry point, scenes (Window, MenuBarExtra, Settings), AppEnvironment + AppDelegate
  Models/      Plain Sendable value types, preference enums, SwiftData `HourlyUsage`
  Services/    Data collection, persistence and @Observable models
  Views/       SwiftUI views: Main/, MenuBar/, Settings/, Components/ (each primary view has a #Preview)
  Utilities/   Formatting helpers (RateFormatter, byte counts)
  Assets.xcassets  Includes `DownloadSeries` / `UploadSeries` chart colors (validated for CVD + contrast, light & dark)
```

## Architecture

- `AppEnvironment.shared` owns all long-lived services (created once); every scene gets them via `.appEnvironment(_:)`, and views read them with `@Environment(Type.self)`. The menu bar and main window share one `NetworkMonitor`.
- `InterfaceCountersReader` reads 64-bit per-interface counters via `sysctl(NET_RT_IFLIST2)` (`if_msghdr2` / `if_data64`). Don't switch back to `getifaddrs`' `if_data` — it is 32-bit and wraps.
- `NetworkMonitor` (`@Observable`, MainActor) samples on a `Task` loop (reads happen off-main via `@concurrent`), computes rates from counter deltas over measured elapsed time, treats counter decreases as resets (delta 0), skips gaps (sleep/suspension), handles sleep/wake via `NSWorkspace`, tracks reachability with `NWPathMonitor`, keeps 1 h of fine samples + 24 h of minute averages, and forwards bytes to `UsageStore`.
- Aggregate totals sum physical interfaces only (`InterfaceCountersReader.countsTowardTotals`) to avoid double counting VPN/bridge/AWDL traffic, unless the user picks a preferred interface.
- `UsageStore` persists hourly totals with SwiftData, batching writes (≈ every 60 s, on sleep and quit).
- `ConnectionsReader` parses `net.inet.{tcp,udp}.pcblist_n`. Those record layouts are not in the public SDK; offsets were verified empirically and every read is bounds-checked. The App Sandbox blocks `proc_name`/`proc_pidinfo` for other processes, so process names come only from `NSRunningApplication` — never fabricate names or per-app bandwidth.
- `MenuBarLabel` renders the status item to a template `NSImage` via `ImageRenderer` (needed for the two-line layout).
- Do not name a type `BandwidthMonitor` — it collides with the module name.

## Build settings to be aware of

- macOS only (`SUPPORTED_PLATFORMS = macosx`), deployment target **macOS 14.0** — gate newer APIs with `#available`. Note `SceneBuilder` doesn't support `if #available`.
- `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` — types are MainActor by default. Mark background/value types `nonisolated` explicitly.
- Approachable concurrency is enabled. App Sandbox and Hardened Runtime are on; user-selected files are read/write (CSV export).

## Conventions

- Swift Concurrency (async/await, `Task`) — no Combine.
- `@Observable` instead of `ObservableObject`; `@State private var` for view state.
- PascalCase types, camelCase members, 4-space indentation, no force unwraps.
- User-facing strings must be localizable (`LocalizedStringKey`, `String(localized:comment:)`); use locale-aware formatters for numbers and byte counts.
- Use system colors/materials and SF Symbols; keep the UI restrained and native (no card-heavy dashboards).
- Tests use Swift Testing (`@Test`, `#expect`); UI tests use XCUIAutomation.
- Keep changes scoped to the requested task.

## Tooling

- Installer (DMG) and app icon: use the `make-installer` skill (`.claude/skills/make-installer/SKILL.md`), which drives `scripts/installer/make-installer.sh`. DMGs go to `releases/`. The app icon is generated from `scripts/installer/icon.swift` via `make-app-icon.sh` — don't hand-edit the PNGs.

- Prefer the `xcode-tools` MCP server: `BuildProject` to build, `XcodeRefreshCodeIssuesInFile` for quick diagnostics, `RenderPreview` for UI checks, `RunAllTests` / `RunSomeTests` for tests.
- `RunCodeSnippet` runs inside the sandboxed app context — useful for probing which system interfaces the sandbox permits.
- Use `DocumentationSearch` for Apple APIs rather than relying on memory.
- The `xcode` agent (`.claude/agents/xcode.md`) handles build/fix/test loops.
