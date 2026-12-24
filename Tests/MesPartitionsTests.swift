import Foundation
import SwiftData
import Testing
@testable import MesPartitions

private let document = Data("""
    <?xml version="1.0"?><score-partwise><part id="P1"><measure number="1"/></part></score-partwise>
    """.utf8)

struct ImportTests {
    @Test func acceptsPlainDocument() throws {
        #expect(try MusicXMLImport.score(in: document) == document)
    }

    @Test(arguments: ["", "pas du XML", "<html/>", "<score-partwise/>", "PK\u{3}\u{4}archive tronquée"])
    func rejectsOtherFiles(content: String) {
        #expect(throws: (any Error).self) { try MusicXMLImport.score(in: Data(content.utf8)) }
    }

    /// Archive compressée avec `zip`, qui contient la partition d'une mesure annoncée par `container.xml`.
    @Test func extractsCompressedDocument() throws {
        let archive = try #require(Data(base64Encoded: compressedScore))
        let score = try MusicXMLImport.score(in: archive)
        #expect(String(decoding: score, as: UTF8.self).contains("<score-partwise"))
    }

    @Test func rejectsDamagedArchive() throws {
        var archive = try #require(Data(base64Encoded: compressedScore))
        for index in 0..<archive.count {
            let original = archive[index]
            archive[index] ^= 0xFF
            // Peu importe le résultat : une archive abîmée ne doit jamais arrêter l'app.
            _ = try? MusicXMLImport.score(in: archive)
            archive[index] = original
        }
        #expect(throws: (any Error).self) { try MusicXMLImport.score(in: archive.dropLast(30)) }
    }
}

struct MeasureTests {
    @Test func findsGroupedRests() {
        let measure = ScoreMeasure(number: "3", hidden: ["4", "5"], page: 0)
        #expect(measure.carries("3") && measure.carries("5"))
        #expect(!measure.carries("6"))
    }
}

@MainActor
struct PlayerTests {
    @Test func quickTempoChangesKeepPosition() async throws {
        let player = VoicePlayer()
        defer { player.close() }
        let measures = (0..<10).map { Double($0) }
        let notes = measures.map { VoicePlayback.Note(pitch: 60, start: $0, duration: 0.5) }
        player.load(VoicePlayback(notes: notes, measures: measures, duration: 10), from: 5)
        player.setTempo(110)
        player.setTempo(120)
        for _ in 0..<100 where player.measure == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(player.isPlaying && player.measure == 5)
    }
}

@MainActor
struct LibraryTests {
    private func makeContext() throws -> ModelContext {
        let configuration = ModelConfiguration(isStoredInMemoryOnly: true)
        return ModelContext(try ModelContainer(for: Score.self, ScoreGroup.self, configurations: configuration))
    }

    private func fill(_ context: ModelContext) throws {
        let folder = ScoreGroup(name: "Noël", colorName: "rose")
        let setlist = ScoreGroup(name: "Concert", colorName: "blue", isSetlist: true)
        context.insert(folder)
        context.insert(setlist)
        let first = Score(title: "Premier", musicXML: document)
        let second = Score(title: "Second", musicXML: document)
        context.insert(first)
        context.insert(second)
        first.group = folder
        first.lastPage = 3
        first.marks = [ScoreMark(measure: 4, text: "respire", destination: 2)]
        first.ink = [PageInk(page: 1, drawing: Data([1, 2, 3]))]
        setlist.setProgram([second, first])
        try context.save()
    }

    @Test func backupRestoresEverything() throws {
        let source = try makeContext()
        try fill(source)
        let backup = try LibraryBackup(data: LibraryBackup(of: source).data())

        let target = try makeContext()
        #expect(try backup.restore(into: target) == 2)
        try target.save()

        let scores = try target.fetch(FetchDescriptor<Score>())
        let first = try #require(scores.first { $0.title == "Premier" })
        #expect(first.group?.name == "Noël")
        #expect(first.lastPage == 3)
        #expect(first.marks.map(\.text) == ["respire"] && first.marks.first?.destination == 2)
        #expect(first.ink.map(\.drawing) == [Data([1, 2, 3])])
        let setlist = try #require(try target.fetch(FetchDescriptor<ScoreGroup>()).first(where: \.isSetlist))
        #expect(setlist.program.map(\.title) == ["Second", "Premier"])
    }

    @Test func restoringTwiceAddsNothing() throws {
        let context = try makeContext()
        try fill(context)
        let backup = try LibraryBackup(of: context)
        #expect(try backup.restore(into: context) == 0)
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<Score>()) == 2)
        #expect(try context.fetchCount(FetchDescriptor<ScoreGroup>()) == 2)
        #expect(try context.fetchCount(FetchDescriptor<ScoreMark>()) == 1)
        #expect(try context.fetchCount(FetchDescriptor<SetlistEntry>()) == 2)
    }

    @Test func restoringKeepsNewerAnnotations() throws {
        let context = try makeContext()
        try fill(context)
        let backup = try LibraryBackup(of: context)
        let first = try #require(try context.fetch(FetchDescriptor<Score>()).first { $0.title == "Premier" })
        first.marks.first?.text = "respire plus tôt"
        _ = try backup.restore(into: context)
        #expect(first.marks.map(\.text) == ["respire plus tôt"])
    }

    @Test func rejectsForeignBackup() {
        #expect(throws: (any Error).self) { try LibraryBackup(data: document) }
    }

    @Test func programFollowsOrderAndDeletions() throws {
        let context = try makeContext()
        try fill(context)
        let setlist = try #require(try context.fetch(FetchDescriptor<ScoreGroup>()).first(where: \.isSetlist))
        setlist.setProgram(setlist.program.reversed())
        try context.save()
        #expect(setlist.program.map(\.title) == ["Premier", "Second"])

        context.delete(try #require(setlist.program.first))
        try context.save()
        #expect(setlist.program.map(\.title) == ["Second"])

        setlist.setProgram([])
        try context.save()
        #expect(try context.fetchCount(FetchDescriptor<SetlistEntry>()) == 0)
        #expect(try context.fetchCount(FetchDescriptor<Score>()) == 1)
    }
}

private let compressedScore = """
    UEsDBBQAAgAIAFK9mF0hlLhnTgAAAGYAAAAWAAAATUVUQS1JTkYvY29udGFpbmVyLnhtbLOxr8jNUShLLSrOzM+zVTLUM1Cyt+OySc7PK0nMzE\
    stsrMpys8vScvMSS1GMBXSSnNydAsSSzJslYqT84tS9YCGKOnb2egjKdZHmMEFAFBLAwQUAAIACABSvZhdJ+rpRnQAAADGAAAACQAAAHNjb3Jl\
    LnhtbFWOSwqEMBBE954iZK9RcNm2VxA8QWbsRcAk0u3v+CrjEN3Wq3oUtLsf1UosLoZGV0WpW8xAvpEpnyzPmxNKvD45wpXno5MZH0XlhkZ31R\
    8H6wn7OLENEUyKwKQJ3uCneks8WVmYVFj8h/h8ps1dfymue5gdUEsBAh4DFAACAAgAUr2YXSGUuGdOAAAAZgAAABYAAAAAAAAAAQAAAKSBAAAA\
    AE1FVEEtSU5GL2NvbnRhaW5lci54bWxQSwECHgMUAAIACABSvZhdJ+rpRnQAAADGAAAACQAAAAAAAAABAAAApIGCAAAAc2NvcmUueG1sUEsFBg\
    AAAAACAAIAewAAAB0BAAAAAA==
    """
