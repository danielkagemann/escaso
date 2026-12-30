# Live data servers

Free servers that answered a test request without an account or key on 30 December 2026. Only the answer was checked. Terms of use, request limits, and long-term reliability still need checking before building anything on them.

`LAT` and `LON` stand for a location; round it to 0.1 degrees as the app does. **In use** marks what Escaso already asks. "Updates" comes from the replies seen or is an estimate.

## Traffic and transport

| Server | What it tells you | Updates | Example address |
|---|---|---|---|
| **adsb.lol** (in use) | Aircraft in the air near you | Seconds | `https://api.adsb.lol/v2/closest/LAT/LON/50` |
| **adsbdb** (in use) | Airline and route of a flight number | On request | `https://api.adsbdb.com/v0/callsign/DLH400` |
| **Transitous** | Next trains, trams, and buses at a stop, with delays where known | Live | `https://api.transitous.org/api/v1/stoptimes?stopId=ID&n=3` (find the ID with `/api/v1/geocode?text=NAME`) |
| **Autobahn** | Warnings, roadworks, and charging stations per motorway | Minutes | `https://verkehr.autobahn.de/o/autobahn/A5/services/warning` |
| **CityBikes** | Free rental bikes per station; one entry in the test was nine hours old | Varies by city | `https://api.citybik.es/v2/networks/callabike-frankfurt` |

## Weather, water, and environment

| Server | What it tells you | Updates | Example address |
|---|---|---|---|
| **Open-Meteo** (in use) | Weather, also rain per quarter hour | 15 min | `https://api.open-meteo.com/v1/forecast?latitude=LAT&longitude=LON&current=temperature_2m` |
| **Open-Meteo Air** (in use) | Air quality, pollen, UV | Hourly | `https://air-quality-api.open-meteo.com/v1/air-quality?latitude=LAT&longitude=LON&current=european_aqi` |
| **Open-Meteo Marine** | Wave height at sea | 15 min | `https://marine-api.open-meteo.com/v1/marine?latitude=54.5&longitude=7.9&current=wave_height` |
| **RainViewer** | Rain radar pictures | 10 min | `https://api.rainviewer.com/public/weather-maps.json` |
| **Pegelonline** | Water level of German rivers | 15 min | `https://www.pegelonline.wsv.de/webservices/rest-api/v2/stations/KAUB/W/currentmeasurement.json` |
| **BfS** | Background radiation at German measuring stations | Hourly | `https://www.imis.bfs.de/ogc/opendata/ows?service=WFS&version=1.1.0&request=GetFeature&typeName=opendata:odlinfo_odl_1h_latest&outputFormat=application/json&maxFeatures=1` |
| **iNaturalist** | Animals and plants people just spotted nearby | As reported | `https://api.inaturalist.org/v1/observations?lat=LAT&lng=LON&radius=10&per_page=1&order_by=created_at` |

## Warnings

| Server | What it tells you | Updates | Example address |
|---|---|---|---|
| **NINA** | Official civil protection warnings in Germany; replace `mowas` with `dwd` for weather, `lhp` for floods, or `police` | As issued | `https://warnung.bund.de/api31/mowas/mapData.json` |
| **Bright Sky** | DWD weather warnings for one place | As issued | `https://api.brightsky.dev/alerts?lat=LAT&lon=LON` |
| **USGS** | Earthquakes worldwide | Minutes | `https://earthquake.usgs.gov/earthquakes/feed/v1.0/summary/4.5_day.geojson` |
| **EMSC** | Earthquakes, from the European centre | Minutes | `https://www.seismicportal.eu/fdsnws/event/1/query?limit=1&format=json` |
| **NASA EONET** | Wildfires, storms, volcanoes | Daily | `https://eonet.gsfc.nasa.gov/api/v3/events?limit=1&status=open` |

## Space

| Server | What it tells you | Updates | Example address |
|---|---|---|---|
| **The Space Devs** (in use) | Next rocket launches; 15 requests an hour | As announced | `https://ll.thespacedevs.com/2.3.0/launches/upcoming/?limit=1&mode=list` |
| **g7vrd** (in use) | ISS passes over a place | On request | `https://api.g7vrd.co.uk/v1/satellite-passes/25544/LAT/LON.json?minelevation=10&hours=24` |
| **Where the ISS at** | Position, height, and speed of the ISS; took 4 seconds | Seconds | `https://api.wheretheiss.at/v1/satellites/25544` |
| **People in space** | Who is up there and since when; a hobby project | By hand | `https://corquaid.github.io/international-space-station-APIs/JSON/people-in-space.json` |
| **NOAA solar wind** | Speed of the solar wind | Minutes | `https://services.swpc.noaa.gov/products/summary/solar-wind-speed.json` |
| **NOAA Kp index** | Strength of geomagnetic storms, a hint for northern lights | 3 hours | `https://services.swpc.noaa.gov/products/noaa-planetary-k-index.json` |

## Energy and money

| Server | What it tells you | Updates | Example address |
|---|---|---|---|
| **aWATTar** | Hourly electricity exchange price in Germany for the next 24 hours | Hourly prices | `https://api.awattar.de/v1/marketdata` |
| **SMARD** | Electricity use and production in Germany; needs a second request for the values | Hourly values | `https://www.smard.de/app/chart_data/410/DE/index_hour.json` |
| **Carbon Intensity** | CO₂ per kWh, Great Britain only | 30 min | `https://api.carbonintensity.org.uk/intensity` |
| **Frankfurter** | Exchange rates | Working days | `https://api.frankfurter.dev/v1/latest?base=EUR&symbols=USD` |
| **mempool.space** | Newest Bitcoin block | About 10 min | `https://mempool.space/api/blocks/tip/height` |

## Knowledge, news, and fun

| Server | What it tells you | Updates | Example address |
|---|---|---|---|
| **Wikimedia stream** | Every edit on Wikipedia and its sister projects as it happens; the connection stays open | Dozens a second | `https://stream.wikimedia.org/v2/stream/recentchange` |
| **Wikipedia featured** | Article of the day | Daily | `https://de.wikipedia.org/api/rest_v1/feed/featured/2026/12/30` |
| **Wikipedia on this day** (in use) | Historical events of a date | Daily | `https://de.wikipedia.org/api/rest_v1/feed/onthisday/events/12/30` |
| **Wikimedia page views** | Most-read articles of the day before | Daily | `https://wikimedia.org/api/rest_v1/metrics/pageviews/top/de.wikipedia/all-access/2026/12/29` |
| **Tagesschau** | German news headlines | Minutes | `https://www.tagesschau.de/api2u/homepage/` |
| **Hacker News** | Top tech stories; returns IDs, titles need a second request | Minutes | `https://hacker-news.firebaseio.com/v0/topstories.json` |
| **OpenLigaDB** | Bundesliga matches and scores | During matches | `https://api.openligadb.de/getmatchdata/bl1` |
| **Radio Browser** | Internet radio stations and the most-clicked ones | Live | `https://de1.api.radio-browser.info/json/stations/topclick/1` |
| **xkcd** | Newest comic | Three times a week | `https://xkcd.com/info.0.json` |
| **abgeordnetenwatch** | Votes in German parliaments | After votes | `https://www.abgeordnetenwatch.de/api/v2/polls?range_end=1` |
| **Nager.Date** | Next public holidays, with federal state | Yearly | `https://date.nager.at/api/v3/NextPublicHolidays/DE` |

## Service status

| Server | What it tells you | Updates | Example address |
|---|---|---|---|
| **Claude Status** | Whether Claude has an outage | Live | `https://status.claude.com/api/v2/status.json` |
| **GitHub Status** | Whether GitHub has an outage | Live | `https://www.githubstatus.com/api/v2/status.json` |

## Did not work in the test

- **energy-charts.info** (electricity price): "Service Unavailable". aWATTar has the price too.
- **netzfrequenzmessung.de** (power grid frequency): no answer within 15 seconds.
- **NASA ISS live values** (`push.lightstreamer.com`): the connection was accepted, but no values arrived in three tries.
- **Open Notify** (`api.open-notify.org`): the ISS position works, but its list of people in space is out of date.
