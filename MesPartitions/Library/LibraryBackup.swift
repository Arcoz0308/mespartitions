import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static let libraryBackup = UTType(exportedAs: "com.mespartitions.backup", conformingTo: .data)
}

/// Copie de toute la bibliothèque dans un seul fichier : partitions, dossiers, listes et annotations.
struct LibraryBackup: Codable {
    struct Folder: Codable {
        var name: String
        var colorName: String
        var position: Int
        var details: String?
        var cover: Data?
        var isSetlist: Bool
        /// Programme d'une liste de concert, en rangs dans `pieces`.
        var program: [Int]
    }

    struct Piece: Codable {
        var title: String
        var importedAt: Date
        var musicXML: Data
        var pronunciation: String
        var voiceID: String?
        /// Rang dans `folders`.
        var folder: Int?
        var position: Int
        var lastPage: Int
        var sampleID: String?
        var details: String?
        var cover: Data?
        var marks: [Mark]
        var ink: [Ink]
    }

    struct Mark: Codable {
        var id: UUID
        var measure: Int
        var text: String
        var destination: Int?
    }

    struct Ink: Codable {
        var page: Int
        var drawing: Data
    }

    private static let currentVersion = 1

    var version = Self.currentVersion
    var folders: [Folder]
    var pieces: [Piece]

    // MARK: Fichier

    init(data: Data) throws {
        struct Header: Decodable { let version: Int }
        let decoder = PropertyListDecoder()
        guard let header = try? decoder.decode(Header.self, from: data) else { throw BackupError.unreadable }
        guard header.version <= Self.currentVersion else { throw BackupError.tooRecent }
        guard let backup = try? decoder.decode(Self.self, from: data) else { throw BackupError.unreadable }
        self = backup
    }

    func data() throws -> Data {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return try encoder.encode(self)
    }

    // MARK: Bibliothèque

    @MainActor
    init(of context: ModelContext) throws {
        let groups = try context.fetch(FetchDescriptor<ScoreGroup>())
        let scores = try context.fetch(FetchDescriptor<Score>())
        let folderRanks = Dictionary(uniqueKeysWithValues: groups.enumerated().map { ($1.persistentModelID, $0) })
        let pieceRanks = Dictionary(uniqueKeysWithValues: scores.enumerated().map { ($1.persistentModelID, $0) })

        folders = groups.map { group in
            Folder(
                name: group.name, colorName: group.colorName, position: group.position, details: group.details,
                cover: group.cover, isSetlist: group.isSetlist,
                program: group.program.compactMap { pieceRanks[$0.persistentModelID] }
            )
        }
        pieces = scores.map { score in
            Piece(
                title: score.title, importedAt: score.importedAt, musicXML: score.musicXML,
                pronunciation: score.pronunciation, voiceID: score.voiceID,
                folder: score.group.flatMap { folderRanks[$0.persistentModelID] },
                position: score.position, lastPage: score.lastPage, sampleID: score.sampleID,
                details: score.details, cover: score.cover,
                marks: score.marks.map {
                    Mark(id: $0.id, measure: $0.measure, text: $0.text, destination: $0.destination)
                },
                ink: score.ink.map { Ink(page: $0.page, drawing: $0.drawing) }
            )
        }
    }

    /// Ajoute ce qui manque sans rien remplacer. Une partition déjà présente mais sans annotation
    /// reçoit celles de la sauvegarde. Renvoie le nombre de partitions ajoutées.
    @MainActor
    func restore(into context: ModelContext) throws -> Int {
        var knownGroups = try context.fetch(FetchDescriptor<ScoreGroup>())
        var knownScores = try context.fetch(FetchDescriptor<Score>())
        var added = 0

        let groups = folders.map { folder in
            if let index = knownGroups.firstIndex(where: { $0.name == folder.name && $0.isSetlist == folder.isSetlist }) {
                return knownGroups.remove(at: index)
            }
            let group = ScoreGroup(name: folder.name, colorName: folder.colorName, isSetlist: folder.isSetlist)
            group.position = folder.position
            group.details = folder.details
            group.cover = folder.cover
            context.insert(group)
            return group
        }

        let scores = pieces.map { piece in
            // La date d'import, au plus fin de l'horloge, identifie une partition même renommée.
            let match = knownScores.firstIndex {
                piece.sampleID == nil
                    ? $0.sampleID == nil && $0.importedAt == piece.importedAt
                    : $0.sampleID == piece.sampleID
            }
            if let match {
                let score = knownScores.remove(at: match)
                if score.marks.isEmpty, score.ink.isEmpty, score.pronunciation.isEmpty { annotate(score, from: piece) }
                return score
            }
            let score = Score(title: piece.title, musicXML: piece.musicXML)
            score.importedAt = piece.importedAt
            score.position = piece.position
            score.lastPage = piece.lastPage
            score.sampleID = piece.sampleID
            score.details = piece.details
            score.cover = piece.cover
            context.insert(score)
            score.group = piece.folder.flatMap { groups.indices.contains($0) ? groups[$0] : nil }
            annotate(score, from: piece)
            added += 1
            return score
        }

        for (folder, group) in zip(folders, groups) where folder.isSetlist {
            let present = group.program
            let missing = folder.program.filter(scores.indices.contains).map { scores[$0] }
                .filter { !present.contains($0) }
            if !missing.isEmpty { group.setProgram(present + missing) }
        }
        return added
    }

    @MainActor
    private func annotate(_ score: Score, from piece: Piece) {
        score.pronunciation = piece.pronunciation
        score.voiceID = score.voiceID ?? piece.voiceID
        score.marks = piece.marks.map { saved in
            let mark = ScoreMark(measure: saved.measure, text: saved.text, destination: saved.destination)
            mark.id = saved.id
            return mark
        }
        score.ink = piece.ink.map { PageInk(page: $0.page, drawing: $0.drawing) }
    }

    private enum BackupError: LocalizedError {
        case unreadable, tooRecent

        var errorDescription: String? {
            switch self {
            case .unreadable: "Ce fichier n’est pas une sauvegarde de Mes Partitions."
            case .tooRecent: "Cette sauvegarde vient d’une version plus récente de l’app. Mets l’app à jour, puis réessaie."
            }
        }
    }
}

/// Fichier proposé à l'enregistrement : une sauvegarde ou une partition.
struct ExportedFile: FileDocument {
    static let readableContentTypes: [UTType] = [.libraryBackup, .musicXML]

    let name: String
    let type: UTType
    let data: Data

    init(name: String, type: UTType, data: Data) {
        self.name = name
        self.type = type
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw CocoaError(.fileReadCorruptFile) }
        self.init(name: configuration.file.filename ?? "", type: configuration.contentType, data: data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
