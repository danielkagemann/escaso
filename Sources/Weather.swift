// Wetter, Sonnenzeiten, Luftqualität und Pollen von Open-Meteo. Die Feldnamen gibt der Dienst vor.

import SwiftUI
import CoreLocation

// MARK: Wetter und Sonne

func weatherURL(_ here: CLLocationCoordinate2D) -> URL {
    let point = rounded(here)
    return URL(string: "https://api.open-meteo.com/v1/forecast?latitude=\(point.lat)&longitude=\(point.lon)&current=temperature_2m,apparent_temperature,wind_speed_10m,weather_code,is_day"
        + "&hourly=temperature_2m,precipitation,snowfall&forecast_hours=13&daily=sunrise,sunset,temperature_2m_min,temperature_2m_max&forecast_days=2&timeformat=unixtime&timezone=auto")!
}

struct Weather: Decodable {
    struct Current: Decodable {
        let temperature_2m: Double
        let apparent_temperature: Double
        let wind_speed_10m: Double
        let weather_code: Int
        let is_day: Int
    }
    struct Hourly: Decodable {
        let time: [TimeInterval]
        let temperature_2m: [Double?]
        let precipitation: [Double?]
        let snowfall: [Double?]
    }
    struct Daily: Decodable {
        let sunrise: [TimeInterval]
        let sunset: [TimeInterval]
        let temperature_2m_min: [Double]
        let temperature_2m_max: [Double]
    }
    let current: Current
    let hourly: Hourly
    let daily: Daily

    /// Gefühlte Temperatur und Wind.
    var feel: String {
        "gefühlt \(Int(current.apparent_temperature.rounded()))° · Wind \(Int(current.wind_speed_10m.rounded())) km/h"
    }

    /// Tiefst- und Höchstwert von heute.
    var range: String? {
        guard let low = daily.temperature_2m_min.first, let high = daily.temperature_2m_max.first else { return nil }
        return "Heute \(Int(low.rounded()))° bis \(Int(high.rounded()))°"
    }

    /// Temperaturverlauf der nächsten 12 Stunden: Höhen von 0 (unten) bis 1 (oben) und der letzte Wert als Text, etwa "20 Uhr: 4°".
    var curve: (heights: [Double], end: String)? {
        let hours = zip(hourly.time, hourly.temperature_2m).compactMap { time, value in value.map { (time: time, value: $0) } }
        guard hours.count > 1, let last = hours.last,
              let low = hours.map(\.value).min(), let high = hours.map(\.value).max() else { return nil }
        // Mindestens 4 Grad Spanne, sonst sähen Schwankungen von Zehntelgraden dramatisch aus.
        let span = max(high - low, 4)
        let bottom = (low + high - span) / 2
        let hour = Date(timeIntervalSince1970: last.time).formatted(Date.FormatStyle(locale: german).hour())
        return (hours.map { ($0.value - bottom) / span }, "\(hour): \(Int(last.value.rounded()))°")
    }

    /// Symbol zum WMO-Wettercode.
    static func symbol(code: Int, day: Bool) -> String {
        switch code {
        case 0: day ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: day ? "cloud.sun.fill" : "cloud.moon.fill"
        case 45, 48: "cloud.fog.fill"
        case 51...57: "cloud.drizzle.fill"
        case 61...67: "cloud.rain.fill"
        case 71...77, 85, 86: "cloud.snow.fill"
        case 80...82: "cloud.heavyrain.fill"
        case 95...: "cloud.bolt.rain.fill"
        default: "cloud.fill"
        }
    }

    /// Temperatur und der nächste Niederschlag der kommenden 12 Stunden.
    func summary(now: Date) -> String {
        let temperature = "\(Int(current.temperature_2m.rounded()))°"
        // Der aktuelle Wettercode kennt auch leichten Regen, der in den Stundenwerten als 0 erscheint.
        if current.weather_code >= 51 {
            return "\(temperature) · \([71, 73, 75, 77, 85, 86].contains(current.weather_code) ? "Schnee" : "Regen")"
        }
        // Jeder Stundenwert ist die Summe der Stunde davor.
        guard let hour = hourly.time.indices.first(where: {
            hourly.time[$0] > now.timeIntervalSince1970 && (hourly.precipitation[$0] ?? 0) >= 0.1
        }) else { return "\(temperature) · 12 Std trocken" }
        let kind = (hourly.snowfall[hour] ?? 0) > 0 ? "Schnee" : "Regen"
        let start = Date(timeIntervalSince1970: hourly.time[hour] - 3600)
        return start <= now ? "\(temperature) · \(kind)" : "\(temperature) · \(kind) ab \(clockText(start))"
    }

    // shortcut: in Polarnacht und Mitternachtssonne liefert Open-Meteo 0 Uhr als Platzhalter, bei Nutzung dort abfangen
    func nextSunEvent(now: Date) -> (name: String, symbol: String, date: Date)? {
        let events = daily.sunrise.map { (name: "Sonnenaufgang", symbol: "sunrise.fill", date: Date(timeIntervalSince1970: $0)) }
            + daily.sunset.map { (name: "Sonnenuntergang", symbol: "sunset.fill", date: Date(timeIntervalSince1970: $0)) }
        return events.filter { $0.date > now }.min { $0.date < $1.date }
    }
}

// MARK: Luft und Pollen

func airURL(_ here: CLLocationCoordinate2D) -> URL {
    let point = rounded(here)
    return URL(string: "https://air-quality-api.open-meteo.com/v1/air-quality?latitude=\(point.lat)&longitude=\(point.lon)"
        + "&current=european_aqi,uv_index,alder_pollen,birch_pollen,grass_pollen,mugwort_pollen,ragweed_pollen")!
}

struct Air: Decodable {
    struct Current: Decodable {
        var european_aqi: Double?
        var uv_index: Double?
        var alder_pollen: Double?
        var birch_pollen: Double?
        var grass_pollen: Double?
        var mugwort_pollen: Double?
        var ragweed_pollen: Double?
    }
    let current: Current

    /// Stufen des europäischen Luftqualitätsindex.
    var quality: String {
        guard let index = current.european_aqi else { return "–" }
        let level = switch index {
        case ..<20: "gut"
        case ..<40: "ordentlich"
        case ..<60: "mäßig"
        case ..<80: "schlecht"
        case ..<100: "sehr schlecht"
        default: "extrem schlecht"
        }
        return "Luft \(level) · \(Int(index.rounded()))"
    }

    var color: Color {
        switch current.european_aqi ?? 0 {
        case ..<40: .green
        case ..<60: .yellow
        case ..<80: .orange
        default: .red
        }
    }

    /// UV-Index mit den Stufen der WHO. Erst ab 3, denn darunter ist kein Sonnenschutz nötig; im Winter fehlt er dadurch meist.
    var uv: String? {
        let index = Int((current.uv_index ?? 0).rounded())
        return switch index {
        case ..<3: nil
        case ..<6: "UV \(index) mittel"
        case ..<8: "UV \(index) hoch"
        case ..<11: "UV \(index) sehr hoch"
        default: "UV \(index) extrem"
        }
    }

    /// Die zwei am stärksten belastenden Pollenarten mit Stufe und Anzahl pro m³.
    /// Außerhalb der Saison und Europas liefert der Dienst keine Werte.
    // shortcut: Die Stufen von MeteoSchweiz gelten für Tagesmittel, hier zählt der Stundenwert; für genaue Angaben über 24 Std mitteln
    var pollen: String {
        // Ab welcher Anzahl die Belastung mittel und hoch ist, hängt von der Pflanze ab.
        let all = [("Erle", current.alder_pollen, 11, 70), ("Birke", current.birch_pollen, 11, 70),
                   ("Gräser", current.grass_pollen, 20, 50), ("Beifuß", current.mugwort_pollen, 6, 15),
                   ("Ambrosia", current.ragweed_pollen, 6, 11)]
        if all.allSatisfy({ $0.1 == nil }) { return "Keine Pollendaten" }
        let top = all.map { name, value, medium, high in
            let count = Int((value ?? 0).rounded())
            return (name: name, count: count, level: count >= high ? 2 : count >= medium ? 1 : 0)
        }
        .filter { $0.count > 0 }.sorted { ($0.level, $0.count) > ($1.level, $1.count) }.prefix(2)
        return top.isEmpty ? "Keine Pollen"
            : top.map { "\($0.name) \(["gering", "mittel", "hoch"][$0.level]) \($0.count)" }.joined(separator: ", ")
    }
}
