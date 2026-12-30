# Ideas

Nothing here is built yet. A good Escaso page can be read in one glance, changes over time, and fits a title, a main line, and a small third line.

There are twelve pages, reached with the arrows or the … menu. Each new page makes AUTO and the arrows take longer, so it should earn its place or be off by default.

**Effort:** S = mostly reuses existing code, M = new data source or calculation, L = new permission, settings, or buttons.

**Source:** "works" means the service answered a test request without a key on 29 December 2026. Terms of use and long-term reliability still need checking before building.

## Top page pick

**Nächster Termin**: the most useful page day to day, and it needs no internet.

## Everyday

| Page                  | Example                        | Source                                                                       | Effort                  |
| --------------------- | ------------------------------ | ---------------------------------------------------------------------------- | ----------------------- |
| **Nächster Termin**   | `Standup · in 12 Min`          | macOS calendar, needs permission                                             | L                       |
| **Müllabfuhr**        | `Morgen: Papier`               | Calendar subscription from the town, could share the appointment page's code | S after Nächster Termin |
| **Erinnerungen**      | `Paket abholen · noch 3 heute` | macOS Reminders, needs permission                                            | L                       |
| **Nächster Feiertag** | `Neujahr · in 3 Tagen`         | date.nager.at, works; must respect the federal state                         | M                       |
| **Zweite Zeitzone**   | `New York · 12:39`             | Mac only, needs a way to choose the city                                     | M                       |

## Fun

| Page                  | Example                  | Source                                            | Effort |
| --------------------- | ------------------------ | ------------------------------------------------- | ------ |
| **Artikel des Tages** | `Rainer Maria Rilke`     | German Wikipedia, works; close to "An diesem Tag" | S      |
| **Bundesliga**        | `Gladbach 2:1 · 94. Min` | openligadb.de, works; needs a chosen team         | M      |

## Improvements to what exists

Effort is a rough estimate; none of these have been tried yet.

| Improvement                   | What it does                                                                                    | Effort |
| ----------------------------- | ----------------------------------------------------------------------------------------------- | ------ |
| **Start at login** (top pick) | A tick in the right-click menu, so Escaso opens by itself after a restart                       | S      |
| **Clickable pages**           | A click opens the matching web page: Wikipedia article, flight on a live map, rocket launch     | S–M    |
| **Urgent pages come forward** | The last ten minutes before a rocket launch or visible ISS pass, or when rain is about to start | M      |
| **AUTO speed**                | 5, 8, or 30 seconds, chosen in the menu (now 8)                                                 | S      |
| **Claude limit forecast**     | "reicht bis 21:40", estimated from the current pace                                             | M      |
| **Claude tokens of the week** | Seven small bars, so today's number can be compared                                             | M      |
| **Another event**             | Click through to a different event on "An diesem Tag"                                           | S      |

## Better as a signal than as a page

These are empty most of the time, so an extra colour or line on an existing page suits them better.

- **Severe weather warning**: show a coloured symbol at the top, like the Claude limit gauge. Source: DWD warnings through brightsky.dev, works.
- **Clouds during the ISS pass**: add "klar" or "bewölkt" to the ISS page. Open-Meteo already supplies the weather page.

## Not usable for now

- **Strompreis or Strommix**: energy-charts.info did not answer within 12 seconds, twice.
- **Nächste Abfahrt**: the free Deutsche Bahn interface at v6.db.transport.rest could not be reached. Local transport operators may offer their own.

## Left out on purpose

- **Uptime and git status**: existed and were removed.
- **More sky and nature pages, and Mac or work pages** such as batteries or a focus timer: not of interest.
- **News, stocks, and email counts**: they pull attention away, which does not suit something always on top.
- **Volume and Wi-Fi**: already in the menu bar.
