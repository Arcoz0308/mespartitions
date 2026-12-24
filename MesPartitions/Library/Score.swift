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
    var group: ScoreGroup?
    /// Place dans l'ordre choisi à la main. À égalité, la plus récente passe devant.
    var position: Int = 0
    var sampleID: String?
    var details: String?
    @Attribute(.externalStorage) var cover: Data?
    @Relationship(deleteRule: .cascade, inverse: \ScoreMark.score) var marks: [ScoreMark] = []
    @Relationship(deleteRule: .cascade, inverse: \PageInk.score) var ink: [PageInk] = []

    init(title: String, musicXML: Data) {
        self.title = title
        self.importedAt = .now
        self.musicXML = musicXML
    }
}

/// Rappel écrit ou lien vers une autre mesure, posé sur une mesure de la partition.
@Model
final class ScoreMark {
    var id: UUID = UUID()
    /// Position de la mesure dans la partition : un numéro imprimé peut se répéter.
    var measure: Int
    var text: String
    /// Mesure d'arrivée d'un lien. `nil` : simple rappel.
    var destination: Int?
    var score: Score?

    init(measure: Int, text: String, destination: Int?) {
        self.measure = measure
        self.text = text
        self.destination = destination
    }
}

/// Encre d'une page, au format `PKDrawing`. Voir `InkLayer` pour l'unité des coordonnées.
@Model
final class PageInk {
    var page: Int
    @Attribute(.externalStorage) var drawing: Data
    var score: Score?

    init(page: Int, drawing: Data) {
        self.page = page
        self.drawing = drawing
    }
}

@Model
final class ScoreGroup {
    var name: String
    var colorName: String
    /// Place dans l'ordre choisi à la main. À égalité, l'ordre alphabétique s'applique.
    var position: Int = 0
    var details: String?
    @Attribute(.externalStorage) var cover: Data?

    init(name: String, colorName: String) {
        self.name = name
        self.colorName = colorName
    }
}
