import CoreLocation
import Testing
@testable import Escaso

@Test("Nächstes Flugzeug in der Luft, plausible Strecke, Richtung und Höhe") func nearest() throws {
    let here = CLLocation(latitude: 50.0333, longitude: 8.5706)
    let planes = #"""
        {"ac":[{"hex":"a","flight":"BODEN1","lat":50.0333,"lon":8.5706,"alt_baro":"ground"},
               {"hex":"b","flight":"FERN1","lat":51,"lon":9,"alt_baro":30000},
               {"hex":"c","flight":"NAH1    ","lat":50.1,"lon":8.6,"alt_baro":2000,"gs":150.5},
               {"hex":"d","flight":"OHNEPOS","alt_baro":2000}]}
        """#
    #expect(try nearestAircraft(decode(AircraftReply.self, planes).ac, to: here)?.aircraft.name == "NAH1")
    #expect(try decode(AircraftReply.self, planes).ac[2].gs == 150.5)
    #expect(try decode(AircraftReply.self, planes).ac[2].mapURL?.absoluteString == "https://adsb.lol/?icao=c")
    let jfk = CLLocation(latitude: 40.64, longitude: -73.78)
    let teheran = CLLocation(latitude: 35.42, longitude: 51.15), istanbul = CLLocation(latitude: 41.26, longitude: 28.74)
    #expect(isPlausible(from: here, to: jfk, plane: here))
    #expect(!isPlausible(from: teheran, to: istanbul, plane: here))
    let north = CLLocation(latitude: 51, longitude: 8.5706), northWest = CLLocation(latitude: 50.5, longitude: 7.84)
    #expect(arrow(bearing(from: here, to: north)) == "↑")
    #expect(arrow(bearing(from: north, to: here)) == "↓")
    #expect(arrow(bearing(from: here, to: northWest)) == "↖")
    #expect(arrow(bearing(from: here, to: istanbul)) == "↘")
    #expect(metersText(feet: 10500) == "3.200 m")
    #expect(speedText(knots: 372) == "690 km/h")
}

@Test("Echte Streckenantwort") func routeReply() throws {
    let route = try decode(RouteReply.self, #"""
        {"response":{"flightroute":{"callsign":"DLH400","callsign_iata":"LH400","airline":{"name":"Lufthansa","icao":"DLH"},
         "origin":{"iata_code":"FRA","latitude":50.03333,"longitude":8.57056,"municipality":"Frankfurt am Main"},
         "destination":{"iata_code":"JFK","latitude":40.6398,"longitude":-73.7789,"municipality":"New York"}}}}
        """#).response.flightroute
    #expect(route.callsign_iata == "LH400")
    #expect(route.airline?.name == "Lufthansa")
    #expect(route.destination.municipality == "New York")
}
