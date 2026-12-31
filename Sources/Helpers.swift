// Gemeinsames: Webabfragen, Rundung des Standorts, deutsche Zeitangaben.

import CoreLocation

let german = Locale(identifier: "de_DE")

/// Lädt JSON und wandelt es um. Wirft bei jedem Fehler, damit die Seite ihn anzeigen kann.
func fetch<T: Decodable>(_ type: T.Type, from url: URL) async throws -> T {
    var request = URLRequest(url: url, timeoutInterval: 15)
    // Ohne eigenen Wert würde macOS den Namen der App mitschicken.
    request.setValue("desktop-widget", forHTTPHeaderField: "User-Agent")
    let (data, response) = try await URLSession.shared.data(for: request)
    guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
    return try JSONDecoder().decode(type, from: data)
}

/// Auf 0,1 Grad (rund 10 km) gerundet, damit der genaue Standort den Mac nicht verlässt. Jede Abfrage muss hier durch.
func rounded(_ here: CLLocationCoordinate2D) -> (lat: String, lon: String) {
    (String(format: "%.1f", here.latitude), String(format: "%.1f", here.longitude))
}

func clockText(_ date: Date) -> String {
    date.formatted(Date.FormatStyle(locale: german).hour().minute())
}

/// Immer nach ISO, egal welche Region der Mac eingestellt hat.
func calendarWeek(_ date: Date) -> Int { Calendar(identifier: .iso8601).component(.weekOfYear, from: date) }

/// Kalendertage zwischen zwei Zeitpunkten, egal zu welcher Uhrzeit.
func days(from start: Date, to end: Date) -> Int {
    let calendar = Calendar.current
    return calendar.dateComponents([.day], from: calendar.startOfDay(for: start), to: calendar.startOfDay(for: end)).day!
}

/// Etwa "heute, 23:49", "morgen, 05:55" oder "Montag, 05:55".
func dayText(_ date: Date, now: Date) -> String {
    let days = days(from: now, to: date)
    let weekday = date.formatted(Date.FormatStyle(locale: german).weekday(.wide))
    return "\(days == 0 ? "heute" : days == 1 ? "morgen" : weekday), \(clockText(date))"
}

/// Große Zahlen kurz, etwa 93K oder 1,5M. Englisch, weil Deutsch daraus "93.000" macht, aber mit Komma.
func short(_ count: Int) -> String {
    count.formatted(.number.notation(.compactName).locale(Locale(identifier: "en_US"))).replacing(".", with: ",")
}

func durationText(_ seconds: TimeInterval) -> String {
    let minutes = Int(seconds) / 60
    return "\(minutes / 60) Std \(minutes % 60) Min"
}
