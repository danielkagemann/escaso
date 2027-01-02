# Escaso

Escaso is a small macOS status card (340 × 64 points) for the bottom-right corner of the screen, next to the Dock. It displays the current clock, your next appointment, Claude Code usage, nearby flight information, local weather, air quality and pollen, the next sunrise/sunset event, the moon phase, the next visible ISS pass, the next rocket launch, a historical event of the day, and a personal countdown. Views can be selected manually or cycled automatically.

The app is written in Swift with AppKit and SwiftUI and packaged as `Escaso.app`. It uses a borderless, non-activating panel that remains above normal windows and is available across Spaces, except next to fullscreen apps.

## Views

- **Uhrzeit** — the current local time in dot-matrix digits, with the day on the left, the month, and the calendar week (ISO 8601, as used in Germany).
- **Nächster Termin** — the next appointment from your macOS calendar within seven days, with day, time, and place. In the last hour the minutes until it starts appear on the left. It stays for five minutes after it has started. All-day, declined, and cancelled events are left out.
- **Claude-Limit verbraucht** — the current session and all-model weekly usage percentages reported by the Claude CLI. Shown as two rings, with the time left in the session and the start of the next week. They turn orange at 80% and red at 95%, and a badge in the same colour then appears on every other view; click it to open this one.
- **Claude-Tokens heute** — input and output tokens used in Claude Code logs for the current local day, with a small bar for each of the last seven days (input plus output, today in orange). The tallest bar is the busiest day, which is also named below.
- **Nächster Flug** — the nearest airborne aircraft to the Mac, with flight number, distance, route, direction, altitude, ground speed, aircraft type, and airline when available. A small radar shows its direction, with north at the top; the outer ring stands for 90 km, and close aircraft are drawn further out so that they stay visible.
- **Wetter** — the current temperature and the next precipitation or dry period based on local weather data, plus the feels-like temperature, wind in km/h, and today's low and high.
- **Luft und Pollen** — the European air quality index and the two most relevant pollen types with level (gering, mittel, hoch) and count in grains per m³ (Europe only, in season). A scale shows which of the six air quality levels applies. The UV index appears next to the title from 3 upwards.
- **Sonne** — the next sunrise or sunset, the time until then, and where the sun is on its way across the day.
- **Mond** — the moon phase, illuminated fraction, and next moonrise.
- **ISS sichtbar** — the next pass of the ISS that is actually visible, with direction and maximum elevation.
- **Raketenstart** — a countdown to the next rocket launch worldwide, with rocket, launch site, and mission.
- **An diesem Tag** — one historical event of this date from the German Wikipedia. It stays the same all day. Point at a shortened text to read all of it.
- **Countdown** — the days left until a date of your own, with your own text. Set both with **Text und Datum wählen …** on the page or **Countdown einstellen …** in the right-click menu. They stay on the Mac. AUTO skips the page while nothing is set or once the day has passed.

| | |
|---|---|
| **Uhrzeit**<br><img src="images/clock.png" width="340" alt="Uhrzeit"> | **Nächster Termin**<br><img src="images/appointment.png" width="340" alt="Nächster Termin"> |
| **Claude-Limit verbraucht**<br><img src="images/limits.png" width="340" alt="Claude-Limit verbraucht"> | **Claude-Tokens heute**<br><img src="images/tokens.png" width="340" alt="Claude-Tokens heute"> |
| **Nächster Flug**<br><img src="images/flight.png" width="340" alt="Nächster Flug"> | **Wetter**<br><img src="images/weather.png" width="340" alt="Wetter"> |
| **Luft und Pollen**<br><img src="images/air.png" width="340" alt="Luft und Pollen"> | **Sonne**<br><img src="images/sun.png" width="340" alt="Sonne"> |
| **Mond**<br><img src="images/moon.png" width="340" alt="Mond"> | **ISS sichtbar**<br><img src="images/iss.png" width="340" alt="ISS sichtbar"> |
| **Raketenstart**<br><img src="images/launch.png" width="340" alt="Raketenstart"> | **An diesem Tag**<br><img src="images/history.png" width="340" alt="An diesem Tag"> |
| **Countdown**<br><img src="images/countdown.png" width="340" alt="Countdown"> |  |

The screenshots use Frankfurt Airport as the location (Madrid for the ISS) and sample values for Claude, the appointment, and the countdown.

The left side shows a picture or the most important number of the view. Click it to jump to any other view, use the arrows on the right to go through them, or click **AUTO** between the arrows to advance automatically. The marks along the right edge show the position; the current one is green while AUTO runs and white otherwise. AUTO moves on every 8 seconds; **AUTO-Tempo** in the right-click menu changes that to 5 or 30, and the choice is remembered. AUTO skips pages with nothing to show, for example when a service cannot be reached or no ISS pass is coming up. They keep refreshing about once a minute and return on their own. Right-click the overlay to quit the app (**Beenden**) or to choose which pages to show. Unticked pages are missing from the page menu and skipped by the arrows and by AUTO, and their data is no longer loaded. The selection is remembered, and at least one page always stays on.

Three views open a matching web page in your browser when you click their text. A small square with an arrow marks them:

- **Nächster Flug**: the aircraft on the live map of [adsb.lol](https://adsb.lol/)
- **Raketenstart**: the page of that launch on [Space Launch Now](https://spacelaunchnow.app/)
- **An diesem Tag**: the German Wikipedia article that Wikipedia lists first for the event, or its start page if there is none

**Aussehen** in the right-click menu switches between three looks; the choice is remembered:

- **Dunkel**: always dark (default)
- **Hell**: always light; a milky glass that lets the colours behind it shine through
- **Glas**: the standard Liquid Glass of macOS. It follows the light or dark appearance set in macOS; in dark appearance it is dimmed so that white text stays readable over bright windows.

Before macOS 26 there is no Liquid Glass; both then use a plain translucent background.

| | |
|---|---|
| **Hell**<br><img src="images/look-light.png" width="340" alt="Light look over a colourful window"> | **Glas**<br><img src="images/look-glass.png" width="340" alt="Glass look over a colourful window"> |

Every five minutes a dot-matrix cat walks through the whole card from left to right, which takes about eight seconds. Click it to send it away, or turn it off and on with **Katze** in the right-click menu; the setting is remembered. With “Reduce motion” enabled in macOS, it stands still instead, and pages change without a fade.

Press **⌃⌥E** (Control-Option-E) in any app to hide Escaso, for example while sharing your screen, and again to bring it back. **Ausblenden** in the right-click menu hides it too. Opening `Escaso.app` again also brings it back, and after a restart it is always visible.

All refreshes, AUTO, and the cat pause while the overlay is not visible, for example when it is hidden, the display is off, or an app runs in fullscreen, and resume as soon as it is visible again. If a service cannot be reached, the view says so instead of showing old data.

## Calendar

The appointment view asks for calendar access when it is first opened, also when AUTO gets there. macOS only offers full access for reading, but Escaso never changes anything. It reads the calendars set up in the Calendar app again every minute while the view is open; appointments stay on the Mac and no internet connection is needed. When access is denied, a link on the page opens the calendar settings of macOS.

The title of the appointment is visible to anyone who sees your screen. Hide Escaso with **⌃⌥E** or untick the page before you share it.

## Claude integration

Escaso reads Claude Code data locally:

- Token totals are aggregated from `~/.claude/projects/**/*.jsonl` files modified in the last seven days. After the first pass, only files that have changed are read again. Entries are de-duplicated by Claude message ID, with input tokens including cache creation tokens. Token data refreshes approximately every minute.
- Usage limits are obtained by running `~/.local/bin/claude -p /usage --safe-mode --no-session-persistence`. The result refreshes approximately every five minutes.
- When reset times are included in the CLI output, Escaso shows the time left until the session resets and the weekly reset date/time next to the limit values.

The Claude CLI executable must be installed at `~/.local/bin/claude`. If the limits are unavailable, the page says why: the executable is missing (**Claude nicht gefunden**), it fails or takes longer than 30 seconds (**Claude antwortet nicht**), no subscription is signed in (**Nicht mit Abo angemeldet**), or its output has changed (**Antwort nicht lesbar**). Without local logs, the token page says **Keine Claude-Logs**. Escaso does not read Claude credentials directly.

## Nearby flight information

The flight view requests location access only when that view is opened. Escaso finds the nearest aircraft from [adsb.lol](https://api.adsb.lol/) and, when a valid callsign is available, looks up route and airline details from [adsbdb](https://api.adsbdb.com/).

For the aircraft-area request, the location is rounded to approximately 0.1 degrees (roughly 10 km) before it is sent. The detailed route lookup uses the aircraft callsign rather than the location. An internet connection is required; if location access is denied or data cannot be retrieved, the overlay reports a corresponding status. When access is denied, a link on the page opens the location settings of macOS.

Flight information is based on third-party ADS-B data and can be incomplete or delayed. Route data is checked for plausibility before it is shown; if the proposed route does not fit the aircraft position, only the callsign or available aircraft details are displayed.

## Weather, air, and sun information

The weather and sun views share one forecast; air quality and pollen come from a separate Open-Meteo request. Escaso requests a forecast from [Open-Meteo](https://open-meteo.com/) using the Mac's approximate location and refreshes it roughly every 15 minutes. The weather summary includes temperature and a precipitation event or a 12-hour dry forecast. The sun view shows the next upcoming sunrise or sunset and its time remaining.

Pollen levels use the per-plant thresholds of [MeteoSwiss](https://www.meteoswiss.admin.ch/dam/jcr:43b4f361-8bc1-4af7-a232-c126de0f2f80/Belastungsklassen-der-allergenen-Pollenarten_E.pdf). Those are defined for daily means, while Escaso applies them to the current hourly value, so treat the level as a guide.

Open-Meteo attribution is shown with the weather, air, and sun data. As with the flight view, location permission and an internet connection are required.

## Moon and ISS

The moon phase and moonrise are calculated on the Mac, without an internet connection. Moonrise is accurate to a few minutes.

ISS passes for the next 72 hours come from [g7vrd.co.uk](https://api.g7vrd.co.uk/), using the location rounded to approximately 0.1 degrees. Escaso then keeps only passes where the ISS is sunlit while it is dark at the Mac's location. Clouds are not considered.

## Rocket launches

Launch dates come from [The Space Devs](https://thespacedevs.com/) and refresh every 15 minutes while the view is in use, because launches are often postponed at short notice. No location is sent. The free service allows 15 requests per hour, so after a failure Escaso waits five minutes before trying again. Launches without a fixed day are skipped, and a time appears only once it is confirmed to the minute.

## On this day

The event list comes from the [German Wikipedia](https://de.wikipedia.org/) (text licensed under CC BY-SA) and is loaded once a day, when the view is first opened. Only the date is sent. Escaso picks one event short enough for three lines, or the shortest one if there is none; the next year brings a different one.

## Requirements

- macOS 14 or later
- Apple Clang/Swift command-line tools
- Claude CLI at `~/.local/bin/claude` for Claude usage/limit views
- Calendar permission for “Nächster Termin”
- Location permission for “Nächster Flug”, “Wetter”, “Luft und Pollen”, “Sonne”, “Mond” (moonrise only), and “ISS sichtbar”
- Internet access for flight, route, weather, air quality, ISS, rocket launch, and Wikipedia lookups

## Build and run

From the project directory:

```sh
./build.sh
open Escaso.app
```

`build.sh` creates `Escaso.app/Contents/Info.plist`, adds the icon from `AppIcon.icns`, compiles `Sources/*.swift` for macOS 14, and signs the app with the first “Apple Development” certificate in the keychain (ad hoc if there is none; macOS then asks for location access again after each build).

The app is an agent-style UI element (no Dock or menu bar item), so after launching it, its overlay should appear in the bottom-right corner of the primary screen, next to the Dock. It is taller than a small Dock and then covers a little of the window behind it. A very wide Dock may be partly covered. It stays above other windows, but macOS notifications appear in front of it.

`AppIcon.icns` holds the dot-matrix cat, and a simpler version of it at 64 px for small sizes on Retina screens. It has no pictures of 32 px or less on purpose, because recent macOS versions put a grey frame around those.

## Source files

| File | Content |
|---|---|
| `main.swift` | Entry point and window |
| `OverlayView.swift` | Pages, their state, and the overlay itself |
| `Symbols.swift` | Hand-drawn matrix clock, rings, week bars, radar, air scale, day arc, moon, astronaut, and rocket |
| `Cat.swift` | The walking dot-matrix cat |
| `Appointment.swift` | Next appointment from the macOS calendar |
| `LocationInfo.swift` | Location access; decides when each service is queried and when data is outdated |
| `Claude.swift` | Tokens from local logs, limits from the Claude CLI |
| `Flight.swift` | Nearest aircraft and its route |
| `Weather.swift` | Weather, sun times, air quality, and pollen |
| `Sky.swift` | Moon calculation and visible ISS passes |
| `Launch.swift` | Next rocket launch |
| `History.swift` | Historical event of the day |
| `Countdown.swift` | Personal countdown and the window to set it |
| `Helpers.swift` | Web requests, location rounding, German time formats |

To add a page, add a case to `Page` in `OverlayView.swift`; the compiler then points to the display code that needs it. If the page can have nothing to show, also add it to `isEmpty`, so that AUTO skips it. If it depends on the location, `isEmpty`, `interval`, `maxAge`, `load`, and `clear` in `LocationInfo.swift` need its source.

## Tests

```sh
./test.sh
```

This runs the unit tests in `Tests/` with Swift Testing, which comes with the Command Line Tools. Add `--filter` and part of a test function's name to run only some of them, for example `./test.sh --filter countdown`. `./test.sh --coverage` also lists how many lines of each source file the tests ran. `Package.swift` exists only for the tests; the app itself is built by `build.sh`, which does not run them.

The tests need no internet connection, location, or Claude login; made-up replies stand in for the services. They cover page selection, appointments (made-up ones, never your calendar), the look and AUTO speed settings, which pages AUTO skips, how often services are asked, when old data is dropped, token logs, Claude limits, weather, air quality and pollen, flights, moon, sun and ISS, rocket launches, historical events, the addresses of the linked web pages, the countdown, the cat, location rounding for every service, and decoding of sample service replies. The look of the overlay, its clicks, and live service requests are not covered.
