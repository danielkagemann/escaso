import Testing
@testable import Escaso

@Test("Am Anfang und Ende ganz außerhalb, in der Mitte vollständig im Bild und in Bewegung") func cat() {
    for tick in [0, WalkingCat.end] {
        #expect(WalkingCat.dots(tick: tick).keys.allSatisfy { !(0..<WalkingCat.columns).contains($0.x) })
    }
    #expect(WalkingCat.dots(tick: 39).keys.allSatisfy { (0..<WalkingCat.columns).contains($0.x) && (0..<WalkingCat.rows).contains($0.y) })
    #expect(WalkingCat.dots(tick: 39) != WalkingCat.dots(tick: 40))
}
