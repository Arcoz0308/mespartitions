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
    /// Page affichée quand la lecture s'est arrêtée.
    var lastPage: Int = 0
    var sampleID: String?
    var details: String?
    @Attribute(.externalStorage) var cover: Data?
    @Relationship(deleteRule: .cascade, inverse: \ScoreMark.score) var marks: [ScoreMark] = []
    @Relationship(deleteRule: .cascade, inverse: \PageInk.score) var ink: [PageInk] = []
    @Relationship(deleteRule: .cascade, inverse: \SetlistEntry.score) var setlistEntries: [SetlistEntry] = []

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

/// Dossier, ou liste de concert quand `isSetlist` est vrai.
@Model
final class ScoreGroup {
    var name: String
    var colorName: String
    /// Place dans l'ordre choisi à la main. À égalité, l'ordre alphabétique s'applique.
    var position: Int = 0
    var details: String?
    @Attribute(.externalStorage) var cover: Data?
    /// Une liste de concert cite des partitions qui restent dans leur dossier.
    var isSetlist: Bool = false
    @Relationship(deleteRule: .cascade, inverse: \SetlistEntry.setlist) var entries: [SetlistEntry] = []

    init(name: String, colorName: String, isSetlist: Bool = false) {
        self.name = name
        self.colorName = colorName
        self.isSetlist = isSetlist
    }

    /// Partitions d'une liste de concert, dans l'ordre du programme.
    var program: [Score] {
        entries.sorted { $0.position < $1.position }.compactMap(\.score)
    }

    /// Fixe le programme d'une liste de concert, dans l'ordre donné.
    func setProgram(_ scores: [Score]) {
        let kept = Dictionary(entries.compactMap { entry in entry.score.map { ($0.persistentModelID, entry) } }) { first, _ in first }
        let program = scores.enumerated().map { position, score in
            let entry = kept[score.persistentModelID] ?? SetlistEntry(score: score)
            entry.position = position
            return entry
        }
        for entry in entries where !program.contains(entry) { entry.modelContext?.delete(entry) }
        entries = program
    }
}

/// Place d'une partition dans une liste de concert.
@Model
final class SetlistEntry {
    var position: Int = 0
    var score: Score?
    var setlist: ScoreGroup?

    init(score: Score) {
        self.score = score
    }
}
