import Foundation
import SwiftData

@Model
final class Score {
    var title: String
    var importedAt: Date
    @Attribute(.externalStorage) var musicXML: Data
    var pronunciation: String = ""
    /// Voix mise en avant, telle que nommée par le lecteur. `nil` : toutes les voix.
    var voiceID: String?
    var showsGuide: Bool = true
    var group: ScoreGroup?
    var sampleID: String?
    var details: String?
    @Attribute(.externalStorage) var cover: Data?

    init(title: String, musicXML: Data) {
        self.title = title
        self.importedAt = .now
        self.musicXML = musicXML
    }
}

@Model
final class ScoreGroup {
    var name: String
    var colorName: String
    var details: String?
    @Attribute(.externalStorage) var cover: Data?

    init(name: String, colorName: String) {
        self.name = name
        self.colorName = colorName
    }
}
