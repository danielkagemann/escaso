// Eine Katze aus Leuchtpunkten, die alle fünf Minuten von links nach rechts durch das Overlay läuft.

import SwiftUI

struct WalkingCat: View {
    let start: Date
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let columns = 84, rows = 14, width = 22
    /// Anzahl der Bilder: ein Punkt pro Bild, bis die Katze ganz hindurch ist.
    static let end = columns + width
    /// Sekunden pro Bild.
    static let frame = 0.08

    /// Kopf und Rumpf; die Lücken im Kopf sind die Augen.
    private static let body = ["............o......o..",
                               "............oo....oo..",
                               "............oooooooo..",
                               "............oo.oo.oo..",
                               "....oooooooooooooooo..",
                               "..oooooooooooooooooo..",
                               "..ooooooooooooooooo...",
                               "..oooooooooooooooo....",
                               "..ooooo...oooooooo...."]
    /// Der Schwanz schwingt zwischen drei Bildern hin und her.
    private static let tails = [["oo..", "o...", "o...", "o...", ".o..", ".ooo"], [".oo.", ".o..", "o...", "o...", ".o..", ".ooo"],
                                ["..oo", "..o.", ".o..", ".o..", ".o..", ".ooo"]]
    /// Schritt eines Beins: Abstand der Pfote von der Hüfte. Am Boden wandert sie so schnell zurück, wie die Katze vorankommt,
    /// sonst würde sie rutschen. In den letzten drei Bildern schwingt sie angehoben nach vorn.
    private static let step = [2, 1, 0, -1, -2, -1, 0, 1]

    var body: some View {
        TimelineView(.periodic(from: start, by: Self.frame)) { timeline in
            // Bei reduzierter Bewegung steht die Katze still in der Mitte.
            let tick = reduceMotion ? Self.end / 2 : Int(timeline.date.timeIntervalSince(start) / Self.frame)
            Canvas { context, size in
                let pitch = size.width / Double(Self.columns)
                let lit = Self.dots(tick: tick)
                for y in 0..<Self.rows {
                    for x in 0..<Self.columns {
                        let dot = CGRect(x: Double(x) * pitch, y: Double(y) * pitch, width: pitch, height: pitch)
                            .insetBy(dx: pitch * 0.1, dy: pitch * 0.1)
                        context.fill(Path(ellipseIn: dot), with: .color(lit[[x, y]] ?? Color.ink.opacity(0.08)))
                    }
                }
            }
        }
        .aspectRatio(Double(Self.columns) / Double(Self.rows), contentMode: .fit)
        .accessibilityElement()
        .accessibilityLabel("Katze")
    }

    /// Die leuchtenden Punkte eines Bildes: Position (Spalte, Zeile) und Farbe.
    static func dots(tick: Int) -> [SIMD2<Int>: Color] {
        let left = tick - width, top = 1
        var dots: [SIMD2<Int>: Color] = [:]
        func draw(_ picture: [String], _ y: Int) {
            for (row, line) in picture.enumerated() {
                for (column, character) in line.enumerated() where character == "o" {
                    dots[[left + column, y + row]] = Color.ink
                }
            }
        }
        /// Vier Punkte hoch, von der Hüfte schräg zur Pfote. Der Versatz bestimmt, wann das Bein im Takt dran ist.
        func leg(hip: Int, offset: Int, color: Color) {
            let phase = (tick + offset) % step.count
            let lifted = phase > 4
            for row in 0..<(lifted ? 3 : 4) {
                let x = left + hip + Int((Double(step[phase] * (row + 1)) / 4).rounded())
                for column in 0..<2 { dots[[x + column, top + 9 + row]] = color }
            }
        }
        // Zuerst die hinteren, dunkleren Beine, damit die vorderen sie verdecken.
        leg(hip: 5, offset: 4, color: Color.ink.opacity(0.4))
        leg(hip: 15, offset: 6, color: Color.ink.opacity(0.4))
        draw(body, top)
        draw(tails[[0, 1, 2, 1][tick / 4 % 4]], top)
        leg(hip: 3, offset: 0, color: Color.ink)
        leg(hip: 13, offset: 2, color: Color.ink)
        return dots
    }
}
