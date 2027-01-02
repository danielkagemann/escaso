import AppKit
import Testing
@testable import Escaso

/// Erfundene Stundenwerte.
private func weather(_ rain: [Double], snow: Double = 0, code: Int = 3) -> Weather {
    Weather(current: .init(temperature_2m: 3.6, apparent_temperature: -0.6, wind_speed_10m: 13.9, weather_code: code, is_day: 1),
            hourly: .init(time: [0, 3600, 7200], precipitation: rain, snowfall: [snow, snow, snow]),
            daily: .init(sunrise: [500, 90000], sunset: [50000, 140000], temperature_2m_min: [-2.6, 0], temperature_2m_max: [4.4, 0]))
}

@Test("Niederschlag und Sonnenzeiten") func summary() {
    let now = Date(timeIntervalSince1970: 1000)
    #expect(weather([5, 0, 0]).summary(now: now) == "4° · 12 Std trocken")
    #expect(weather([0, 1, 0]).summary(now: now) == "4° · Regen")
    #expect(weather([0, 0, 1], snow: 1).summary(now: now) == "4° · Schnee ab \(clockText(Date(timeIntervalSince1970: 3600)))")
    #expect(weather([0, 0, 0]).nextSunEvent(now: now)?.name == "Sonnenuntergang")
    #expect(weather([0, 0, 0]).nextSunEvent(now: Date(timeIntervalSince1970: 60000))?.date.timeIntervalSince1970 == 90000)
    #expect(weather([0, 0, 0], code: 61).summary(now: now) == "4° · Regen")
    #expect(weather([0, 0, 0], code: 73).summary(now: now) == "4° · Schnee")
}

@Test("Stand der Sonne: morgens 0, abends 1, nachts nichts") func dayProgress() {
    func progress(_ time: TimeInterval) -> Double? { weather([0, 0, 0]).dayProgress(now: Date(timeIntervalSince1970: time)) }
    #expect(progress(499) == nil)
    #expect(progress(500) == 0)
    #expect(progress(25250) == 0.5)
    #expect(progress(50000) == nil)
    #expect(progress(115000) == 0.5)
}

@Test("Alle Symbole gibt es in macOS") func symbols() {
    let symbols = (0...99).flatMap { [Weather.symbol(code: $0, day: true), Weather.symbol(code: $0, day: false)] }
        + ["leaf.fill", "calendar", "calendar.badge.clock", "gauge.medium", "chevron.up", "chevron.down",
           "sparkles", "arrow.up.right.square", "sun.horizon.fill", "book.closed.fill"]
    for name in Set(symbols) {
        #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "Symbol fehlt: \(name)")
    }
}

@Test("Tagesspanne, gefühlte Temperatur und Wind") func temperatures() {
    #expect(weather([0, 0, 0]).range == "Heute -3° bis 4°")
    #expect(weather([0, 0, 0]).feel == "gefühlt -1° · Wind 14 km/h")
}

@Test("Echte Wetterantwort") func weatherReply() throws {
    let forecast = try decode(Weather.self, #"""
        {"current":{"time":1798491600,"interval":900,"temperature_2m":7.5,"apparent_temperature":4.0,"wind_speed_10m":13.9,"weather_code":3,"is_day":0},
         "hourly":{"time":[1798491600,1798495200],"precipitation":[0.00,0.40],"snowfall":[0.00,null]},
         "daily":{"time":[1798412400],"sunrise":[1798442632],"sunset":[1798471825],"temperature_2m_max":[11.0],"temperature_2m_min":[4.7]}}
        """#)
    #expect(forecast.summary(now: Date(timeIntervalSince1970: 1798492000)) == "8° · Regen")
    #expect(forecast.range == "Heute 5° bis 11°")
}

@Test("Luft, UV und Pollen") func air() {
    #expect(Air(current: .init(european_aqi: 34, alder_pollen: 0, birch_pollen: 3, grass_pollen: 42.4, mugwort_pollen: 1)).pollen
        == "Gräser mittel 42, Birke gering 3")
    // Wenige Ambrosia-Pollen belasten mehr als viele Birkenpollen.
    #expect(Air(current: .init(birch_pollen: 60, grass_pollen: 19, ragweed_pollen: 11)).pollen == "Ambrosia hoch 11, Birke mittel 60")
    #expect(Air(current: .init(uv_index: 2.4)).uv == nil)
    #expect(Air(current: .init()).uv == nil)
    #expect(Air(current: .init(uv_index: 2.5)).uv == "UV 3 mittel")
    #expect(Air(current: .init(uv_index: 8)).uv == "UV 8 sehr hoch")
    #expect(Air(current: .init(european_aqi: 34, grass_pollen: 0)).pollen == "Keine Pollen")
    #expect(Air(current: .init(european_aqi: 34)).pollen == "Keine Pollendaten")
    #expect(Air(current: .init(european_aqi: 34)).quality == "Luft ordentlich · 34")
}

@Test("Echte Luftantwort") func airReply() throws {
    let air = try decode(Air.self, #"""
        {"current":{"time":"2026-12-28T22:00","interval":3600,"european_aqi":34,"uv_index":6.0,"alder_pollen":1.0,"birch_pollen":2.0,
         "grass_pollen":3.0,"mugwort_pollen":4.0,"ragweed_pollen":5.0}}
        """#).current
    #expect([air.european_aqi, air.uv_index, air.alder_pollen, air.birch_pollen, air.grass_pollen, air.mugwort_pollen, air.ragweed_pollen]
        == [34, 6, 1, 2, 3, 4, 5])
}
