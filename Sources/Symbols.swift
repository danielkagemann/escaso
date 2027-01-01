// Selbst gezeichnete Bilder: Matrixuhr, Ringe, Balken, Radar, Skala und Tagesbogen, Mond, Astronaut und Rakete.

import SwiftUI

/// Farben mit je einer Fassung für dunklen und hellen Grund, damit man sie auf beiden lesen kann.
extension Color {
    /// Schrift und Zeichnungen. Anders als .primary ohne Transparenz, sonst wären Überlappungen in den Zeichnungen zu sehen.
    static let ink = adaptive(dark: .white, light: NSColor(white: 0.1, alpha: 1))
    static let accent = adaptive(dark: NSColor(red: 0.18, green: 0.84, blue: 0.76, alpha: 1), light: NSColor(red: 0, green: 0.3, blue: 0.26, alpha: 1))
    static let warning = adaptive(dark: .systemOrange, light: NSColor(red: 0.5, green: 0.2, blue: 0, alpha: 1))
    static let critical = adaptive(dark: .systemRed, light: NSColor(red: 0.6, green: 0, blue: 0.05, alpha: 1))
    static let rose = adaptive(dark: .systemPink, light: NSColor(red: 0.7, green: 0, blue: 0.25, alpha: 1))
    /// Schrift auf einer Fläche in .warning oder .critical.
    static let onBadge = adaptive(dark: .black, light: .white)

    fileprivate static func adaptive(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
    }
}

/// Uhrzeit wie auf einer Leuchtanzeige: Ziffern aus 5 x 7 Punkten, auch die dunklen Punkte sind schwach zu sehen.
struct MatrixClock: View {
    let text: String

    /// Die Ziffern 0 bis 9. Eine Zahl je Punktzeile, jedes ihrer fünf Bits ist ein Punkt: 17 = 10001 = links und rechts an.
    static let digits: [[Int]] = [
        [14, 17, 17, 17, 17, 17, 14], [4, 12, 4, 4, 4, 4, 14], [14, 17, 1, 2, 4, 8, 31], [31, 2, 4, 2, 1, 17, 14],
        [2, 6, 10, 18, 31, 2, 2], [31, 16, 30, 1, 1, 17, 14], [6, 8, 16, 30, 17, 17, 14], [31, 1, 2, 4, 8, 8, 8],
        [14, 17, 17, 14, 17, 17, 14], [14, 17, 17, 15, 1, 2, 12],
    ]

    var body: some View {
        Canvas { context, size in
            // HH:MM:SS sind sechs Ziffern zu 5, zwei Doppelpunkte zu 1 und sieben Lücken zu 1 Spalte.
            let pitch = size.width / 39
            var column = 0
            for character in text {
                let digit = character.wholeNumberValue
                let rows = digit.map { Self.digits[$0] } ?? [0, 0, 1, 0, 1, 0, 0]
                let width = digit == nil ? 1 : 5
                for (row, bits) in rows.enumerated() {
                    for x in 0..<width {
                        let lit = bits >> (width - 1 - x) & 1 == 1
                        // Der Doppelpunkt hat keine dunklen Punkte.
                        guard lit || digit != nil else { continue }
                        let dot = CGRect(x: Double(column + x) * pitch, y: Double(row) * pitch, width: pitch, height: pitch)
                            .insetBy(dx: pitch * 0.1, dy: pitch * 0.1)
                        context.fill(Path(ellipseIn: dot), with: .color(lit ? .accent : Color.ink.opacity(0.08)))
                    }
                }
                column += width + 1
            }
        }
        .aspectRatio(39 / 7, contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel(text)
    }
}

/// Verbrauch als Ringe: außen das Fenster von fünf Stunden, innen die Woche.
struct LimitRings: View {
    let session: Double
    let week: Double
    static let weekColor = Color.adaptive(dark: NSColor(red: 0.56, green: 0.66, blue: 1, alpha: 1), light: NSColor(red: 0.2, green: 0.28, blue: 0.72, alpha: 1))

    var body: some View {
        ZStack {
            ring(session, .accent)
            ring(week, Self.weekColor).padding(8)
        }
        .padding(3).frame(width: 48, height: 48)
    }

    private func ring(_ percent: Double, _ color: Color) -> some View {
        ZStack {
            Circle().stroke(Color.ink.opacity(0.17), lineWidth: 6)
            Circle().trim(from: 0, to: min(1, percent / 100)).stroke(Limits.warning(percent) ?? color, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
    }
}

/// Ein Balken pro Tag mit dem Anfangsbuchstaben darunter, der letzte ist heute. Der höchste Tag füllt die Höhe.
struct WeekBars: View {
    let values: [Int]
    let today: Date

    var body: some View {
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(values.indices, id: \.self) { index in
                let isToday = index == values.count - 1
                VStack(spacing: 1) {
                    // Auch ein Tag ohne Tokens bleibt als Strich sichtbar.
                    RoundedRectangle(cornerRadius: 1.2)
                        .fill(isToday ? AnyShapeStyle(Color.warning.gradient) : AnyShapeStyle(Color.ink.opacity(0.45)))
                        .frame(width: 6, height: max(1, 38 * Double(values[index]) / Double(max(1, values.max()!))))
                    Text(day(index)).font(.system(size: 7.5, weight: isToday ? .bold : .medium))
                        .foregroundStyle(Color.ink.opacity(isToday ? 1 : 0.75)).fixedSize().frame(width: 6, height: 9)
                }
            }
        }
        .frame(height: 48, alignment: .bottom)
    }

    private func day(_ index: Int) -> String {
        let date = Calendar.current.date(byAdding: .day, value: index - values.count + 1, to: today)!
        return date.formatted(Date.FormatStyle(locale: german).weekday(.narrow))
    }
}

/// Der Standort in der Mitte, Norden oben, und das Flugzeug in seiner Richtung. Der äußere Ring steht für 90 km, so weit wird gesucht.
struct Radar: View {
    /// Leer, solange kein Flugzeug gefunden ist.
    let plane: (bearing: Double, kilometers: Double)?

    var body: some View {
        Canvas { context, size in
            let center = CGPoint(x: size.width / 2, y: size.height / 2), reach = size.width / 2 - 1
            func circle(_ middle: CGPoint, _ radius: Double) -> Path {
                Path(ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius, width: 2 * radius, height: 2 * radius))
            }
            for radius in [reach, reach / 2] { context.stroke(circle(center, radius), with: .color(Color.ink.opacity(0.4)), lineWidth: 1) }
            context.fill(circle(center, 2), with: .color(Color.ink))
            if let plane {
                // Die Wurzel rückt nahe Flugzeuge nach außen, sonst lägen fast alle auf dem Standort. Ganz am Rand würde der Punkt abgeschnitten.
                let distance = min(0.85, max(0.3, (plane.kilometers / 90).squareRoot())) * reach
                let point = CGPoint(x: center.x + sin(plane.bearing) * distance, y: center.y - cos(plane.bearing) * distance)
                context.fill(circle(point, 6.5), with: .color(.accent.opacity(0.25)))
                context.fill(circle(point, 3.2), with: .color(.accent))
            }
        }
        .frame(width: 48, height: 48)
    }
}

/// Die sechs Stufen des Luftqualitätsindex, je 20 Punkte breit, mit einem Zeiger auf dem aktuellen Wert.
struct AirScale: View {
    let index: Double
    private static let colors: [Color] = [.cyan, .green, .yellow, .orange, .red, .purple]

    var body: some View {
        HStack(spacing: 1.5) {
            ForEach(Self.colors, id: \.self) { Capsule().fill($0).frame(width: 7.75, height: 4) }
        }
        .padding(.top, 5)
        .overlay(alignment: .topLeading) {
            Path { $0.addLines([CGPoint(x: -2.6, y: 0), CGPoint(x: 2.6, y: 0), CGPoint(x: 0, y: 4)]) }.fill(Color.ink)
                .offset(x: min(5.9, max(0.1, index / 20)) * 9.25)
        }
    }
}

/// Weg der Sonne von Auf- bis Untergang; nachts ohne Sonne.
struct DayArc: View {
    let progress: Double?

    var body: some View {
        Canvas { context, size in
            let ground = size.height - 3, reach = size.width / 2 - 4
            func point(_ part: Double) -> CGPoint {
                CGPoint(x: size.width / 2 - cos(part * .pi) * reach, y: ground - sin(part * .pi) * (ground - 4))
            }
            var arc = Path(), horizon = Path()
            arc.addLines(stride(from: 0.0, through: 1, by: 0.05).map(point))
            horizon.addLines([CGPoint(x: 0, y: ground), CGPoint(x: size.width, y: ground)])
            context.stroke(arc, with: .color(Color.ink.opacity(0.4)), lineWidth: 1.4)
            context.stroke(horizon, with: .color(Color.ink.opacity(0.4)), lineWidth: 1)
            if let progress {
                let sun = point(progress)
                context.fill(Path(ellipseIn: CGRect(x: sun.x - 3.5, y: sun.y - 3.5, width: 7, height: 7)), with: .color(.yellow))
            }
        }
        .frame(width: 58, height: 34)
    }
}

/// Der Mond mit genau dem beleuchteten Anteil. Die Systemsymbole zeigen die helle Seite auf dunklem Grund verkehrt herum.
// shortcut: Ansicht der Nordhalbkugel, auf der Südhalbkugel wäre sie gespiegelt
struct MoonSymbol: View {
    let angle: Double

    var body: some View {
        Canvas { context, size in
            let radius = size.width / 2
            // Zunehmend ist die rechte Seite hell, abnehmend die linke.
            let side = angle < 180 ? 1.0 : -1.0
            let edge = cos(angle * .pi / 180)
            func point(_ height: Double, _ width: Double) -> CGPoint {
                CGPoint(x: radius + side * width * radius * sqrt(1 - height * height), y: radius + height * radius)
            }
            // Außen am hellen Rand hinunter, dann an der Schattengrenze zurück.
            let heights = stride(from: -1.0, through: 1.0, by: 0.05).map { min($0, 1) }
            var lit = Path()
            lit.addLines(heights.map { point($0, 1) } + heights.reversed().map { point($0, edge) })
            context.fill(Path(ellipseIn: CGRect(origin: .zero, size: size)), with: .color(Color.ink.opacity(0.15)))
            context.fill(lit, with: .color(Color(red: 1, green: 0.93, blue: 0.7)))
        }
        .frame(width: 44, height: 44)
    }
}

/// Schwebender Astronaut mit Sicherungsleine als weiße Silhouette, gezeichnet auf einem Feld von 44 x 38 Punkten und vergrößert.
struct AstronautSymbol: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 44, y: size.height / 38)
            func limb(_ points: [CGPoint], _ width: Double) {
                var path = Path()
                path.addLines(points)
                context.stroke(path, with: .color(Color.ink), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ radius: Double) {
                context.fill(Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: radius), with: .color(Color.ink))
            }
            var line = Path()
            line.move(to: CGPoint(x: 24, y: 23))
            line.addCurve(to: CGPoint(x: 43, y: 27), control1: CGPoint(x: 33, y: 40), control2: CGPoint(x: 36, y: 16))
            context.stroke(line, with: .color(Color.ink), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))

            // Rucksack und Rumpf, dann Arme, Beine und Helm.
            box(9.5, 13, 5, 11, 1.5)
            box(13, 13.5, 11.5, 12.5, 4)
            limb([CGPoint(x: 22, y: 17), CGPoint(x: 29, y: 18), CGPoint(x: 32.5, y: 11.5)], 4)
            limb([CGPoint(x: 15, y: 18), CGPoint(x: 8, y: 25), CGPoint(x: 3.5, y: 22)], 4)
            limb([CGPoint(x: 16, y: 24), CGPoint(x: 13.5, y: 30.5), CGPoint(x: 7, y: 33.5)], 4.6)
            limb([CGPoint(x: 21.5, y: 24), CGPoint(x: 24, y: 30), CGPoint(x: 21.5, y: 35)], 4.6)
            context.fill(Path(ellipseIn: CGRect(x: 12.5, y: 1, width: 13, height: 13)), with: .color(Color.ink))
            // Das Visier ist ausgestanzt.
            context.blendMode = .destinationOut
            context.fill(Path(roundedRect: CGRect(x: 16.5, y: 4.2, width: 8, height: 6.2), cornerRadius: 3), with: .color(.black))
        }
        .frame(width: 48.6, height: 42)
    }
}

/// Schräg aufsteigende Rakete als weiße Silhouette mit Flamme, aufrecht gezeichnet auf einem Feld von 20 x 38 Punkten und vergrößert.
struct RocketSymbol: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 20, y: size.height / 38)
            func shape(_ color: Color, from start: CGPoint, _ curves: [(to: CGPoint, control: CGPoint)]) {
                var path = Path()
                path.move(to: start)
                for curve in curves { path.addQuadCurve(to: curve.to, control: curve.control) }
                context.fill(path, with: .color(color))
            }
            // Flamme, Flossen, dann der Rumpf mit Spitze.
            shape(.orange, from: CGPoint(x: 7, y: 28), [(CGPoint(x: 10, y: 38), CGPoint(x: 5.5, y: 33)),
                                                        (CGPoint(x: 13, y: 28), CGPoint(x: 14.5, y: 33))])
            shape(Color.ink, from: CGPoint(x: 6, y: 17), [(CGPoint(x: 1, y: 29), CGPoint(x: 0.5, y: 21)),
                                                       (CGPoint(x: 19, y: 29), CGPoint(x: 10, y: 22)),
                                                       (CGPoint(x: 14, y: 17), CGPoint(x: 19.5, y: 21))])
            shape(Color.ink, from: CGPoint(x: 10, y: 0), [(CGPoint(x: 14, y: 26.5), CGPoint(x: 18.5, y: 11)),
                                                       (CGPoint(x: 6, y: 26.5), CGPoint(x: 10, y: 26.5)),
                                                       (CGPoint(x: 10, y: 0), CGPoint(x: 1.5, y: 11))])
            // Das Fenster ist ausgestanzt.
            context.blendMode = .destinationOut
            context.fill(Path(ellipseIn: CGRect(x: 7.4, y: 9, width: 5.2, height: 5.2)), with: .color(.black))
        }
        .frame(width: 24.2, height: 46)
        .rotationEffect(.degrees(35))
    }
}
