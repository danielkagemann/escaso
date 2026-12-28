# Escaso

Escaso is a small macOS status overlay for the top-right corner of the screen. It displays the current clock, system uptime, Claude Code usage, and nearby flight information. Views can be selected manually or cycled automatically.

The app is implemented in a single Swift/AppKit/SwiftUI source file (`main.swift`) and packaged as `Escaso.app`. It uses a borderless, non-activating panel that remains above normal windows and is available across Spaces.

## Views

- **Uhrzeit** — the current local time.
- **Laufzeit** — time elapsed since the Mac was booted, excluding sleep time.
- **Claude-Limit verbraucht** — the current session and all-model weekly usage percentages reported by the Claude CLI.
- **Claude-Tokens heute** — input and output tokens used in Claude Code logs for the current local day.
- **Nächster Flug** — the nearest airborne aircraft to the Mac's approximate location, including distance, direction, altitude, aircraft type, route, and airline when available.

Use the page icons to select a view, or enable **AUTO** to advance one page every five seconds. Right-click the overlay and choose **Beenden** to quit the app.

## Claude integration

Escaso reads Claude Code data locally:

- Token totals are aggregated from `~/.claude/projects/**/*.jsonl` files modified today. Entries are de-duplicated by Claude message ID, with input tokens including cache creation tokens. Token data refreshes approximately every minute.
- Usage limits are obtained by running `~/.local/bin/claude -p /usage --safe-mode --no-session-persistence`. The result refreshes approximately every five minutes.

The Claude CLI executable must be installed at `~/.local/bin/claude`. If Claude usage data or the executable is unavailable, the corresponding overlay value is shown as `–`. Escaso does not read Claude credentials directly.

## Nearby flight information

The flight view requests location access only when that view is opened. Escaso finds the nearest aircraft from [adsb.lol](https://api.adsb.lol/) and, when a valid callsign is available, looks up route and airline details from [adsbdb](https://api.adsbdb.com/).

For the aircraft-area request, the location is rounded to approximately 0.1 degrees (roughly 10 km) before it is sent. The detailed route lookup uses the aircraft callsign rather than the location. An internet connection is required; if location access is denied or data cannot be retrieved, the overlay reports a corresponding status.

Flight information is based on third-party ADS-B data and can be incomplete or delayed. Route data is checked for plausibility before it is shown; if the proposed route does not fit the aircraft position, only the callsign or available aircraft details are displayed.

## Requirements

- macOS 14 or later
- Apple Clang/Swift command-line tools
- Claude CLI at `~/.local/bin/claude` for Claude usage/limit views
- Location permission for “Nächster Flug”
- Internet access for flight and route lookups

## Build and run

From the project directory:

```sh
./build.sh
open Escaso.app
```

`build.sh` creates `Escaso.app/Contents/Info.plist`, compiles `main.swift` for macOS 14, ad-hoc signs the app, and runs the built-in `--check` self-check.

The app is an agent-style UI element (no Dock or menu bar item), so after launching it, its overlay should appear in the top-right corner of the primary screen.

## Self-check

The executable includes a lightweight validation mode:

```sh
Escaso.app/Contents/MacOS/Escaso --check
```

It checks token-log parsing and deduplication, uptime formatting, Claude usage-limit parsing, flight-area URL generation, nearest-aircraft selection, route plausibility, compass arrows, and altitude formatting. It then prints the live limit/token/boot information available on the machine.
