import Foundation

/// One channel, movie or episode sent from the BRICKS IPTV screens.
struct PlayItem: Codable {
    let title: String?
    let sub: String?
    let url: String
    let live: Bool?
    let key: String?
}

/// What the screens ask the built-in player to play.
struct PlayRequest: Codable {
    let items: [PlayItem]
    let index: Int?
    let start: Double?      // milliseconds
    let ua: String?
    let aspect: Int?
    let bufferSec: Int?
}

/// Sent back to the screens when the player closes (to save "continue watching").
struct PlayResult: Codable {
    let key: String
    let pos: Double         // milliseconds
    let dur: Double         // milliseconds, -1 for live
    let index: Int
}
