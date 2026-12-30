import Foundation

/// Die Antworten in den Tests sind gekürzte echte: Ein falsch geschriebenes Feld fällt hier auf statt erst auf dem Bildschirm.
func decode<T: Decodable>(_ type: T.Type, _ json: String) throws -> T {
    try JSONDecoder().decode(type, from: Data(json.utf8))
}
