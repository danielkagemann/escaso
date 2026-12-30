// Selbst gezeichnete Bilder: Matrixuhr, Temperaturkurve, Mond, Astronaut und Rakete.

import SwiftUI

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
                        context.fill(Path(ellipseIn: dot), with: .color(lit ? .mint : .white.opacity(0.08)))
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

/// Dünne Linie durch die Höhen von 0 (unten) bis 1 (oben), mit einem Punkt am Anfang für jetzt.
struct Curve: View {
    let heights: [Double]

    var body: some View {
        Canvas { context, size in
            // Rand, damit Punkt und Linie nicht abgeschnitten werden.
            let area = CGRect(origin: .zero, size: size).insetBy(dx: 3, dy: 3)
            let points = heights.enumerated().map { index, height in
                CGPoint(x: area.minX + area.width * Double(index) / Double(heights.count - 1), y: area.maxY - area.height * height)
            }
            var line = Path()
            line.addLines(points)
            context.stroke(line, with: .color(.mint), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            context.fill(Path(ellipseIn: CGRect(x: points[0].x - 2.5, y: points[0].y - 2.5, width: 5, height: 5)), with: .color(.mint))
        }
    }
}

/// Ein Balken pro Tag mit dem Wochentag darunter, der letzte ist heute. Der höchste Tag füllt die Höhe.
struct WeekBars: View {
    let values: [Int]
    let today: Date

    var body: some View {
        HStack(alignment: .bottom, spacing: 4) {
            ForEach(values.indices, id: \.self) { index in
                let isToday = index == values.count - 1
                VStack(spacing: 2) {
                    // Auch ein Tag ohne Tokens bleibt als Strich sichtbar.
                    RoundedRectangle(cornerRadius: 2)
                        .fill(isToday ? AnyShapeStyle(.orange.gradient) : AnyShapeStyle(.white.opacity(0.35)))
                        .frame(width: 10, height: max(2, 48 * Double(values[index]) / Double(max(1, values.max()!))))
                    Text(day(index)).font(.system(size: 9, weight: isToday ? .bold : .regular))
                        .foregroundStyle(.white.opacity(isToday ? 1 : 0.75))
                }
            }
        }
        .frame(height: 64, alignment: .bottom)
    }

    private func day(_ index: Int) -> String {
        let date = Calendar.current.date(byAdding: .day, value: index - values.count + 1, to: today)!
        return date.formatted(Date.FormatStyle(locale: german).weekday(.narrow))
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
            context.fill(Path(ellipseIn: CGRect(origin: .zero, size: size)), with: .color(.white.opacity(0.15)))
            context.fill(lit, with: .color(Color(red: 1, green: 0.93, blue: 0.7)))
        }
        .frame(width: 30, height: 30)
    }
}

/// Schwebender Astronaut mit Sicherungsleine als weiße Silhouette, gezeichnet auf einem Feld von 44 x 38 Punkten.
struct AstronautSymbol: View {
    var body: some View {
        Canvas { context, _ in
            func limb(_ points: [CGPoint], _ width: Double) {
                var path = Path()
                path.addLines(points)
                context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round))
            }
            func box(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ radius: Double) {
                context.fill(Path(roundedRect: CGRect(x: x, y: y, width: width, height: height), cornerRadius: radius), with: .color(.white))
            }
            var line = Path()
            line.move(to: CGPoint(x: 24, y: 23))
            line.addCurve(to: CGPoint(x: 43, y: 27), control1: CGPoint(x: 33, y: 40), control2: CGPoint(x: 36, y: 16))
            context.stroke(line, with: .color(.white), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))

            // Rucksack und Rumpf, dann Arme, Beine und Helm.
            box(9.5, 13, 5, 11, 1.5)
            box(13, 13.5, 11.5, 12.5, 4)
            limb([CGPoint(x: 22, y: 17), CGPoint(x: 29, y: 18), CGPoint(x: 32.5, y: 11.5)], 4)
            limb([CGPoint(x: 15, y: 18), CGPoint(x: 8, y: 25), CGPoint(x: 3.5, y: 22)], 4)
            limb([CGPoint(x: 16, y: 24), CGPoint(x: 13.5, y: 30.5), CGPoint(x: 7, y: 33.5)], 4.6)
            limb([CGPoint(x: 21.5, y: 24), CGPoint(x: 24, y: 30), CGPoint(x: 21.5, y: 35)], 4.6)
            context.fill(Path(ellipseIn: CGRect(x: 12.5, y: 1, width: 13, height: 13)), with: .color(.white))
            // Das Visier ist ausgestanzt.
            context.blendMode = .destinationOut
            context.fill(Path(roundedRect: CGRect(x: 16.5, y: 4.2, width: 8, height: 6.2), cornerRadius: 3), with: .color(.black))
        }
        .frame(width: 44, height: 38)
    }
}

/// Schräg aufsteigende Rakete als weiße Silhouette mit Flamme, aufrecht gezeichnet auf einem Feld von 20 x 38 Punkten.
struct RocketSymbol: View {
    var body: some View {
        Canvas { context, _ in
            func shape(_ color: Color, from start: CGPoint, _ curves: [(to: CGPoint, control: CGPoint)]) {
                var path = Path()
                path.move(to: start)
                for curve in curves { path.addQuadCurve(to: curve.to, control: curve.control) }
                context.fill(path, with: .color(color))
            }
            // Flamme, Flossen, dann der Rumpf mit Spitze.
            shape(.orange, from: CGPoint(x: 7, y: 28), [(CGPoint(x: 10, y: 38), CGPoint(x: 5.5, y: 33)),
                                                        (CGPoint(x: 13, y: 28), CGPoint(x: 14.5, y: 33))])
            shape(.white, from: CGPoint(x: 6, y: 17), [(CGPoint(x: 1, y: 29), CGPoint(x: 0.5, y: 21)),
                                                       (CGPoint(x: 19, y: 29), CGPoint(x: 10, y: 22)),
                                                       (CGPoint(x: 14, y: 17), CGPoint(x: 19.5, y: 21))])
            shape(.white, from: CGPoint(x: 10, y: 0), [(CGPoint(x: 14, y: 26.5), CGPoint(x: 18.5, y: 11)),
                                                       (CGPoint(x: 6, y: 26.5), CGPoint(x: 10, y: 26.5)),
                                                       (CGPoint(x: 10, y: 0), CGPoint(x: 1.5, y: 11))])
            // Das Fenster ist ausgestanzt.
            context.blendMode = .destinationOut
            context.fill(Path(ellipseIn: CGRect(x: 7.4, y: 9, width: 5.2, height: 5.2)), with: .color(.black))
        }
        .frame(width: 20, height: 38)
        .rotationEffect(.degrees(35))
        .frame(width: 40, height: 38)
    }
}
