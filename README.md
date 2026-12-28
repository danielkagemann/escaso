# Escaso

Escaso is a small macOS status overlay for the top-right corner of the screen. It displays a current clock and, through tab buttons or automatic page rotation, system uptime and Claude Code usage information.

The app is implemented as a single Swift/AppKit/SwiftUI source file (`main.swift`) and is packaged as `Escaso.app`. It uses a borderless, non-activating panel that remains above normal windows and is available across Spaces.

## Views

- **Uhrzeit** — the current local time.
- **Laufzeit** — time elapsed since the Mac was booted, excluding sleep time.
- **Claude-Limit verbraucht** — the current session and all-model weekly usage percentages reported by the Claude CLI.
- **Claude-Tokens heute** — input and output tokens used in Claude Code logs for the current local day.

Use the page icons to select a view, or enable **AUTO** to advance one page every five seconds. Right-click the overlay and choose **Beenden** to quit the app.

## Claude integration

Escaso reads Claude Code data locally:

- Token totals are aggregated from `~/.claude/projects/**/*.jsonl` files modified today. Entries are de-duplicated by Claude message ID, with input tokens including cache creation tokens. Token data refreshes approximately every minute.
- Usage limits are obtained by running `~/.local/bin/claude -p /usage --safe-mode --no-session-persistence`. The result refreshes approximately every five minutes.

The Claude CLI executable must be installed at `~/.local/bin/claude`. If Claude usage data or the executable is unavailable, the corresponding overlay value is shown as `–`. Escaso does not read Claude credentials directly.

## Requirements

- macOS 14 or later
- Apple Clang/Swift command-line tools
- Claude CLI at `~/.local/bin/claude` for Claude usage/limit views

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

It checks token-log parsing and deduplication, uptime formatting, and Claude usage-limit parsing, then prints the live limit/token/boot information available on the machine.
