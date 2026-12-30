// Selbsttest, läuft nach jedem Bauen mit "Escaso --check".

import AppKit
import CoreLocation
import SwiftUI
import simd

private func decode<T: Decodable>(_ type: T.Type, _ json: String) -> T {
    try! JSONDecoder().decode(type, from: Data(json.utf8))
}

/// Bricht mit einem Fehler ab, sobald eine Erwartung nicht stimmt. Die Prüfungen brauchen kein Internet,
/// nur die letzte Zeile zeigt zur Kontrolle die echten Claude-Werte.
func selfCheck() {
    // Claude-Logs: doppelte Einträge, Einträge von gestern und abgeschnittene Zeilen
    func line(_ id: String, _ time: String, _ output: Int) -> String {
        #"{"timestamp":"\#(time)","message":{"id":"\#(id)","usage":{"input_tokens":2,"cache_creation_input_tokens":10,"cache_read_input_tokens":999,"output_tokens":\#(output)}}}"#
    }
    let log = [line("alt", "2026-01-01T23:59:59.999Z", 100),
               line("a", "2026-01-02T00:00:00.000Z", 1),
               line("a", "2026-01-02T00:00:01.000Z", 5),
               line("b", "2026-01-02T10:00:00.000Z", 7),
               #"{"usage" abgeschnitten"#].joined(separator: "\n")
    var seen: [String: Tokens] = [:]
    collect(Data(log.utf8), since: "2026-01-02T00:00:00.000Z", into: &seen)
    precondition(seen == ["a": Tokens(input: 12, output: 5), "b": Tokens(input: 12, output: 7)])

    // Seitenauswahl: Ausgeblendete werden übersprungen, nach der letzten geht es vorn weiter
    precondition(Page.clock.next(hidden: []) == .limits && Page.clock.next(hidden: [.limits, .tokens]) == .flight)
    precondition(Page.countdown.next(hidden: [.clock]) == .limits)
    precondition(Page.clock.next(hidden: [.countdown, .history], backwards: true) == .launch && Page.flight.next(hidden: [.tokens], backwards: true) == .limits)
    precondition(Page.moon.next(hidden: Set(Page.allCases).subtracting([.moon])) == .moon)

    // Zeitangaben
    precondition(durationText(59 * 60) == "0 Std 59 Min")
    precondition(durationText(14 * 3600 + 30 * 60) == "14 Std 30 Min")

    // Claude-Limits: Prozente, Warnfarben und Zeitpunkte aus dem Text der CLI
    let limits = Limits("Current session: 2% used · 8m of 5h\nCurrent week (all models): 100% used · day 4 of 7")
    precondition(limits?.session == 2 && limits?.week == 100)
    precondition(limits?.resets == "")
    precondition(Limits("Not logged in") == nil)
    precondition(Limits.warning(79) == nil && Limits.warning(80) == .orange && Limits.warning(95) == .red)
    let resets = Limits("Current session: 5% used · 51m of 5h · resets Dec 29 at 2:20am (Europe/Berlin)\nCurrent week (all models): 9% used · day 4 of 7 · resets Jan 1, 2027 at 12pm (Europe/Berlin)")?.resets
    precondition(resets == "Neu um 2:20 · Woche ab 1.1., 12:00")

    // Wetter: Niederschlag, Symbole und Sonnenzeiten mit erfundenen Stundenwerten
    func weather(_ rain: [Double], snow: Double = 0, code: Int = 3) -> Weather {
        Weather(current: .init(temperature_2m: 3.6, apparent_temperature: -0.6, wind_speed_10m: 13.9, weather_code: code, is_day: 1),
                hourly: .init(time: [0, 3600, 7200], temperature_2m: [3, nil, 5], precipitation: rain, snowfall: [snow, snow, snow]),
                daily: .init(sunrise: [500, 90000], sunset: [50000, 140000], temperature_2m_min: [-2.6, 0], temperature_2m_max: [4.4, 0]))
    }
    let now = Date(timeIntervalSince1970: 1000)
    precondition(weather([5, 0, 0]).summary(now: now) == "4° · 12 Std trocken")
    precondition(weather([0, 1, 0]).summary(now: now) == "4° · Regen")
    precondition(weather([0, 0, 1], snow: 1).summary(now: now) == "4° · Schnee ab \(clockText(Date(timeIntervalSince1970: 3600)))")
    precondition(weather([0, 0, 0]).nextSunEvent(now: now)?.name == "Sonnenuntergang")
    precondition(weather([0, 0, 0]).nextSunEvent(now: Date(timeIntervalSince1970: 60000))?.date.timeIntervalSince1970 == 90000)
    precondition(weather([0, 0, 0], code: 61).summary(now: now) == "4° · Regen")
    precondition(weather([0, 0, 0], code: 73).summary(now: now) == "4° · Schnee")
    let symbols = (0...99).flatMap { [Weather.symbol(code: $0, day: true), Weather.symbol(code: $0, day: false)] }
        + ["sunrise.fill", "sunset.fill", "leaf.fill", "gauge.medium", "chevron.left", "chevron.right", "ellipsis"]
    for name in Set(symbols) {
        precondition(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "Symbol fehlt: \(name)")
    }
    // Temperaturkurve: Lücken fallen weg, kleine Schwankungen bleiben flach
    precondition(weather([0, 0, 0]).curve?.heights == [0.25, 0.75] && weather([0, 0, 0]).curve?.end.hasSuffix("Uhr: 5°") == true)
    precondition(weather([0, 0, 0]).range == "Heute -3° bis 4°")
    precondition(weather([0, 0, 0]).feel == "gefühlt -1° · Wind 14 km/h")

    // Rundung: Keine Abfrage darf den genauen Standort enthalten
    let here = CLLocation(latitude: 50.0333, longitude: 8.5706)
    precondition(areaURL(here.coordinate).path == "/v2/point/50.0/8.6/50")
    for url in [areaURL, weatherURL, airURL, issURL].map({ $0(here.coordinate).absoluteString }) {
        precondition(url.contains("50.0") && url.contains("8.6") && !url.contains("50.03") && !url.contains("8.57"), "Ungerundet: \(url)")
    }

    // Flug: nächstes Flugzeug in der Luft, plausible Strecke, Richtung und Höhe
    let planes = #"""
        {"ac":[{"hex":"a","flight":"BODEN1","lat":50.0333,"lon":8.5706,"alt_baro":"ground"},
               {"hex":"b","flight":"FERN1","lat":51,"lon":9,"alt_baro":30000},
               {"hex":"c","flight":"NAH1    ","lat":50.1,"lon":8.6,"alt_baro":2000,"gs":150.5},
               {"hex":"d","flight":"OHNEPOS","alt_baro":2000}]}
        """#
    precondition(nearestAircraft(decode(AircraftReply.self, planes).ac, to: here)?.aircraft.name == "NAH1")
    precondition(decode(AircraftReply.self, planes).ac[2].gs == 150.5)
    let jfk = CLLocation(latitude: 40.64, longitude: -73.78)
    let teheran = CLLocation(latitude: 35.42, longitude: 51.15), istanbul = CLLocation(latitude: 41.26, longitude: 28.74)
    precondition(isPlausible(from: here, to: jfk, plane: here))
    precondition(!isPlausible(from: teheran, to: istanbul, plane: here))
    let north = CLLocation(latitude: 51, longitude: 8.5706), northWest = CLLocation(latitude: 50.5, longitude: 7.84)
    precondition(arrow(from: here, to: north) == "↑" && arrow(from: north, to: here) == "↓")
    precondition(arrow(from: here, to: northWest) == "↖" && arrow(from: here, to: istanbul) == "↘")
    precondition(metersText(feet: 10500) == "3.200 m" && speedText(knots: 372) == "690 km/h")

    // Luft und Pollen
    precondition(Air(current: .init(european_aqi: 34, alder_pollen: 0, birch_pollen: 3, grass_pollen: 42.4, mugwort_pollen: 1)).pollen
        == "Gräser mittel 42, Birke gering 3")
    // Wenige Ambrosia-Pollen belasten mehr als viele Birkenpollen.
    precondition(Air(current: .init(birch_pollen: 60, grass_pollen: 19, ragweed_pollen: 11)).pollen == "Ambrosia hoch 11, Birke mittel 60")
    precondition(Air(current: .init(uv_index: 2.4)).uv == nil && Air(current: .init()).uv == nil)
    precondition(Air(current: .init(uv_index: 2.5)).uv == "UV 3 mittel" && Air(current: .init(uv_index: 8)).uv == "UV 8 sehr hoch")
    precondition(Air(current: .init(european_aqi: 34, grass_pollen: 0)).pollen == "Keine Pollen")
    precondition(Air(current: .init(european_aqi: 34)).pollen == "Keine Pollendaten")
    precondition(Air(current: .init(european_aqi: 34)).quality == "Luft ordentlich · 34")

    // Sonnenaufgang laut Open-Meteo: Die Sonne steht dann 0,83 Grad unter dem Horizont.
    let place = CLLocationCoordinate2D(latitude: 50, longitude: 8.6)
    let sunrise = Date(timeIntervalSince1970: 1798529039)
    let sunHeight = asin(dot(unitVector(lat: 50 * .pi / 180, lon: 8.6 * .pi / 180), sunVector(sunrise))) * 180 / .pi
    precondition(abs(sunHeight + 0.83) < 0.2)
    // Aufgänge und Phasen laut US Naval Observatory für 50,0 / 8,6, Zeiten in UTC.
    let utc = Date.ISO8601FormatStyle()
    for (day, rise, phase) in [("2026-12-29", "22:50", "Abnehmender Mond"), ("2027-01-07", "07:33", "Neumond"),
                               ("2027-01-15", "09:56", "Zunehmender Halbmond"), ("2027-01-22", "16:03", "Vollmond"),
                               ("2027-06-10", "10:04", "Zunehmende Sichel")] {
        let expected = try! utc.parse("\(day)T\(rise):00Z")
        let found = nextMoonrise(after: expected - 6 * 3600, at: place)!
        precondition(abs(found.timeIntervalSince(expected)) < 240, "Mondaufgang \(day): \(found)")
        precondition(moonPhase(try! utc.parse("\(day)T17:00:00Z")).text.hasPrefix(phase), "Mondphase \(day)")
    }
    // Gegen eine unabhängige Bahnrechnung geprüft: morgens am Ende sichtbar, nachts im Erdschatten.
    let morning = ISSPass(start: "2026-12-29T04:48:31.677Z", end: "2026-12-29T04:59:16.677Z", aos_azimuth: 287, los_azimuth: 128)
    let night = ISSPass(start: "2026-12-29T01:34:51.677Z", end: "2026-12-29T01:45:46.677Z", aos_azimuth: 259, los_azimuth: 77)
    precondition(morning.sighting(from: place) != nil && night.sighting(from: place) == nil)
    precondition(compass(-90) == "W" && compass(359) == "N" && compass(128) == "SO")

    // Mondaufgang nach Mitternacht: Übermorgen darf nicht "morgen" heißen
    let evening = Calendar.current.date(from: DateComponents(year: 2027, month: 12, day: 18, hour: 23))!
    precondition(dayText(evening + 1800, now: evening).hasPrefix("heute") && dayText(evening + 7200, now: evening).hasPrefix("morgen"))
    precondition(dayText(evening + 90000, now: evening).hasPrefix("Montag"))

    // Gekürzte echte Antworten: Ein falsch geschriebenes Feld fällt hier auf statt erst auf dem Bildschirm.
    let forecast = decode(Weather.self, #"""
        {"current":{"time":1798491600,"interval":900,"temperature_2m":7.5,"apparent_temperature":4.0,"wind_speed_10m":13.9,"weather_code":3,"is_day":0},
         "hourly":{"time":[1798491600,1798495200],"temperature_2m":[7.5,-2.5],"precipitation":[0.00,0.40],"snowfall":[0.00,null]},
         "daily":{"time":[1798412400],"sunrise":[1798442632],"sunset":[1798471825],"temperature_2m_max":[11.0],"temperature_2m_min":[4.7]}}
        """#)
    precondition(forecast.summary(now: Date(timeIntervalSince1970: 1798492000)) == "8° · Regen" && forecast.range == "Heute 5° bis 11°" && forecast.curve?.heights == [1, 0])
    let air = decode(Air.self, #"""
        {"current":{"time":"2026-12-28T22:00","interval":3600,"european_aqi":34,"uv_index":6.0,"alder_pollen":1.0,"birch_pollen":2.0,
         "grass_pollen":3.0,"mugwort_pollen":4.0,"ragweed_pollen":5.0}}
        """#).current
    precondition([air.european_aqi, air.uv_index, air.alder_pollen, air.birch_pollen, air.grass_pollen, air.mugwort_pollen, air.ragweed_pollen]
        == [34, 6, 1, 2, 3, 4, 5])
    let route = decode(RouteReply.self, #"""
        {"response":{"flightroute":{"callsign":"DLH400","callsign_iata":"LH400","airline":{"name":"Lufthansa","icao":"DLH"},
         "origin":{"iata_code":"FRA","latitude":50.03333,"longitude":8.57056,"municipality":"Frankfurt am Main"},
         "destination":{"iata_code":"JFK","latitude":40.6398,"longitude":-73.7789,"municipality":"New York"}}}}
        """#).response.flightroute
    precondition(route.callsign_iata == "LH400" && route.airline?.name == "Lufthansa" && route.destination.municipality == "New York")
    let passes = decode(ISSReply.self, #"""
        {"norad_id":25544,"passes":[{"start":"2026-12-29T04:48:31.677Z","tca":"2026-12-29T04:54:01.677Z",
         "end":"2026-12-29T04:59:16.677Z","aos_azimuth":287,"los_azimuth":128,"max_elevation":45.0}]}
        """#).passes
    precondition(passes.first?.sighting(from: place) != nil)

    // An diesem Tag: Auswahl nach Jahr, zu lange Texte nur im Notfall
    let long = String(repeating: "x", count: 111)
    let history = decode(HistoryReply.self, #"{"events":[{"text":"A","year":1911,"pages":[]},{"text":"\#(long)","year":1950},{"text":"B","year":-44}]}"#)
    precondition(history.pick(year: 2026)?.yearText == "1911" && history.pick(year: 2027)?.yearText == "44 v. Chr.")
    precondition(HistoryReply(events: [history.events[1]]).pick(year: 2026)?.year == 1950 && HistoryReply(events: []).pick(year: 2026) == nil)
    let july = Calendar.current.date(from: DateComponents(year: 2027, month: 7, day: 4))!
    precondition(historyURL(july).path.hasSuffix("/events/07/04"))

    // Raketenstart: Vergangene und nur grob geplante werden übersprungen, eine Uhrzeit steht nur bei festem Termin
    func launch(_ net: String, _ precision: Int) -> String {
        #"{"net":"\#(net)","net_precision":{"id":\#(precision)},"rocket":{"configuration":{"name":"Falcon 9"}},"mission":{"name":"USSF-494"},"pad":{"location":{"name":"Vandenberg SFB, CA, USA"}}}"#
    }
    let launches = decode(LaunchReply.self, "{\"results\":[\(launch("2026-12-30T01:28:11Z", 0)),\(launch("2026-12-31T00:00:00Z", 7)),\(launch("2027-01-16T14:00:00Z", 2))]}")
    let (exact, vague) = (launches.results[0], launches.results[2])
    let liftoff = exact.date!
    precondition(launches.next(after: liftoff - 1)?.net == exact.net && launches.next(after: liftoff)?.net == vague.net)
    precondition(launches.next(after: vague.date!) == nil && exact.details == "Vandenberg SFB · USSF-494")
    precondition(exact.countdown(now: liftoff - 754) == "in 12:34 Min")
    precondition(exact.countdown(now: liftoff - 7260) == "\(clockText(liftoff)) · in 2 Std 1 Min")
    precondition(exact.countdown(now: liftoff - 4 * 86400).hasSuffix(" · in 4 Tagen"))
    precondition(vague.countdown(now: vague.date! - 60) == "heute")

    // Eigener Countdown: Es zählt der Kalendertag, nicht die Uhrzeit
    let holiday = Countdown(text: "Urlaub", date: july + 12 * 3600)
    precondition(holiday.remaining(now: july - 60) == "morgen" && holiday.remaining(now: july + 86340) == "heute")
    precondition(holiday.remaining(now: july - 23 * 86400) == "in 23 Tagen" && holiday.remaining(now: july + 86400) == "vorbei")

    // Katze: am Anfang und Ende ganz außerhalb, in der Mitte vollständig im Bild und in Bewegung
    for tick in [0, WalkingCat.end] {
        precondition(WalkingCat.dots(tick: tick).keys.allSatisfy { !(0..<WalkingCat.columns).contains($0.x) })
    }
    precondition(WalkingCat.dots(tick: 39).keys.allSatisfy { (0..<WalkingCat.columns).contains($0.x) && (0..<WalkingCat.rows).contains($0.y) })
    precondition(WalkingCat.dots(tick: 39) != WalkingCat.dots(tick: 40))

    print("ok, Limits:", claudeLimits() as Any, "heute:", claudeTokensToday() as Any)
}
