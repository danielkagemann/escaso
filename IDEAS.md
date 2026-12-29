# Page ideas

Nothing here is built yet. A good Escaso page can be read in one glance, changes over time, and fits a title, a main line, and a small third line.

The icon row holds eleven pages plus AUTO and is full. A new page should replace one or be off by default.

**Effort:** S = mostly reuses existing code, M = new data source or calculation, L = new permission, settings, or buttons.

**Source:** "works" means the service answered a test request without a key on 29 December 2026. Terms of use and long-term reliability still need checking before building.

## Top picks

1. **Nächster Termin**: the most useful page day to day, and it needs no internet.
2. **Planeten heute Abend**: fits sun, moon, and ISS, and can be calculated on the Mac.
3. **Sternschnuppen**: small, needs no internet, and reuses the moon phase.

## Everyday

| Page | Example | Source | Effort |
|---|---|---|---|
| **Nächster Termin** | `Standup · in 12 Min` | macOS calendar, needs permission | L |
| **Müllabfuhr** | `Morgen: Papier` | Calendar subscription from the town, could share the appointment page's code | S after Nächster Termin |
| **Erinnerungen** | `Paket abholen · noch 3 heute` | macOS Reminders, needs permission | L |
| **Nächster Feiertag** | `Neujahr · in 3 Tagen` | date.nager.at, works; must respect the federal state | M |
| **Countdown** | `Urlaub · in 23 Tagen` | Own date, needs an input field | L |
| **Zweite Zeitzone** | `New York · 12:39` | Mac only, needs a way to choose the city | M |

## Sky and nature

| Page | Example | Source | Effort |
|---|---|---|---|
| **Planeten heute Abend** | `Jupiter · ab 19:10 im Osten` | Calculated on the Mac | M |
| **Sternschnuppen** | `Quadrantiden · in 5 Tagen` | Fixed yearly table, plus the existing moon phase for "dark enough?" | S |
| **Polarlicht** | `Kp 2 · keine Chance` | NOAA forecast, works; in Germany only interesting on rare days | M |
| **Tageslänge** | `8 Std 7 Min · +1 Min` | Sun times from the existing forecast | S |
| **Pegel** | `Rhein · 270 cm` | pegelonline.wsv.de, works; federal waterways only | M |
| **Nordsee** | `7° Wasser · 2,8 m Wellen` | Open-Meteo Marine, works; needs a chosen place on the coast | M |
| **Letztes Erdbeben** | `Stärke 3,1 · 240 km` | seismicportal.eu, works | M |

## Work and Mac

| Page | Example | Source | Effort |
|---|---|---|---|
| **Akkus** | `Mac 82% · Maus 40%` | Mac only; which accessories report a level is unchecked | M |
| **Fokus-Timer** | `17:32 · noch 2 Runden` | Mac only, first page with its own buttons | L |
| **Claude-Status** | `Alles in Ordnung` | status.claude.com, works; better as a warning colour on the limit icon | S |

## Fun

| Page | Example | Source | Effort |
|---|---|---|---|
| **Artikel des Tages** | `Rainer Maria Rilke` | German Wikipedia, works; close to "An diesem Tag" | S |
| **Bundesliga** | `Gladbach 2:1 · 94. Min` | openligadb.de, works; needs a chosen team | M |

## Better as a signal than as a page

These are empty most of the time, so an extra colour or line on an existing page suits them better.

- **Severe weather warning**: colour the weather icon like the Claude limit icon. Source: DWD warnings through brightsky.dev, works.
- **Clouds during the ISS pass**: add "klar" or "bewölkt" to the ISS page. Open-Meteo already supplies the weather page.
- **ISS reminder**: switch to the ISS page ten minutes before a visible pass.

## Not usable for now

- **Strompreis or Strommix**: energy-charts.info did not answer within 12 seconds, twice.
- **Nächste Abfahrt**: the free Deutsche Bahn interface at v6.db.transport.rest could not be reached. Local transport operators may offer their own.

## Left out on purpose

- **Uptime and git status**: existed and were removed.
- **News, stocks, and email counts**: they pull attention away, which does not suit something always on top.
- **Volume and Wi-Fi**: already in the menu bar.
