import ImageIO
import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: [SortDescriptor(\Score.position), SortDescriptor(\Score.importedAt, order: .reverse)])
    private var scores: [Score]
    @Query(sort: [SortDescriptor(\ScoreGroup.position), SortDescriptor(\ScoreGroup.name)])
    private var groups: [ScoreGroup]

    @AppStorage("librarySort") private var sort = LibrarySort.manual
    @AppStorage("libraryLayout") private var layout = LibraryLayout.tiles
    @AppStorage("samplesPosition") private var samplesPosition = -2
    @AppStorage("ungroupedPosition") private var ungroupedPosition = -1
    @AppStorage("sampleOrder") private var sampleOrder = ""

    @State private var path: [LibraryDestination] = []
    @State private var query = ""
    @State private var fileRequest = FileRequest.scores(nil)
    @State private var isPickingFile = false
    @State private var isWorking = false
    @State private var exported: ExportedFile?
    @State private var pendingReplacement: Score?
    @State private var choosingProgram: ScoreGroup?
    @State private var editing: TileEditor?
    @State private var notice: String?
    @State private var pendingDeletion: Deletion?
    @State private var reordering: LibraryFolder?

    private static let samples = [
        SampleScore(id: "BWV269", title: "Aus meines Herzens Grunde", details: "J. S. Bach · SATB"),
        SampleScore(id: "AmazingGrace", title: "Amazing Grace", details: "SATB · Paroles en anglais"),
        SampleScore(id: "StilleNacht", title: "Stille Nacht", details: "SATB · Paroles en allemand"),
        SampleScore(id: "OComeAllYeFaithful", title: "O Come, All Ye Faithful", details: "SATB · Paroles en anglais"),
        SampleScore(id: "Hallelujah", title: "Hallelujah #1", details: "Mark Feezell · SATB · Quatre pages"),
        SampleScore(id: "EtudePupitres", title: "Étude de pupitres", details: "Quatre portées · Triolets"),
        SampleScore(id: "Exemple", title: "Exemple choral", details: "Ténor, baryton et basse sur une portée")
    ]

    private var folders: [ScoreGroup] { groups.filter { !$0.isSetlist } }
    private var setlists: [ScoreGroup] { groups.filter(\.isSetlist) }

    var body: some View {
        NavigationStack(path: $path) {
            homeView
                .navigationDestination(for: LibraryDestination.self) { destination in
                    destinationView(destination)
                }
        }
        .sheet(item: $editing) { editor in
            TileForm(editor: editor) { title, details, color, cover in
                saveEditor(editor, title: title, details: details, color: color, cover: cover)
            }
        }
        .sheet(item: $reordering) { folder in
            ReorderView(items: manualItems(in: folder)) { saveOrder($0, in: folder) }
        }
        .sheet(item: $choosingProgram) { setlist in
            SetlistPicker(choices: setlistChoices, selection: setlist.program.map(\.persistentModelID)) { scores in
                setlist.setProgram(scores)
                saveLibrary()
            }
        }
        .fileImporter(
            isPresented: $isPickingFile,
            allowedContentTypes: fileRequest.types,
            allowsMultipleSelection: fileRequest.allowsSeveralFiles,
            onCompletion: receiveFiles
        )
        .fileExporter(
            isPresented: Binding(get: { exported != nil }, set: { if !$0 { exported = nil } }),
            document: exported,
            contentType: exported?.type ?? .musicXML,
            defaultFilename: exported?.name
        ) { result in
            if case .failure(let error) = result { notice = error.localizedDescription }
        }
        .onOpenURL(perform: open)
        .onChange(of: path) {
            // Une partition reste lisible sans qu'il faille toucher l'écran.
            if case .score = path.last {
                UIApplication.shared.isIdleTimerDisabled = true
            } else {
                UIApplication.shared.isIdleTimerDisabled = false
            }
        }
        .overlay {
            if isWorking {
                ProgressView().controlSize(.large).padding(32).glassEffect(.regular, in: .rect(cornerRadius: 24))
            }
        }
        .disabled(isWorking)
        .alert(
            "Bibliothèque",
            isPresented: Binding(
                get: { notice != nil },
                set: { if !$0 { notice = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(notice ?? "")
        }
        .alert(
            pendingDeletion?.title ?? "",
            isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            presenting: pendingDeletion
        ) { deletion in
            Button("Supprimer", role: .destructive) { delete(deletion) }
            Button("Annuler", role: .cancel) {}
        } message: { deletion in
            Text(deletion.message)
        }
        .alert(
            "Remplacer le fichier ?",
            isPresented: Binding(
                get: { pendingReplacement != nil },
                set: { if !$0 { pendingReplacement = nil } }
            ),
            presenting: pendingReplacement
        ) { score in
            Button("Choisir un fichier") { pickFiles(for: .replacement(score)) }
            Button("Annuler", role: .cancel) {}
        } message: { score in
            Text("La nouvelle version prendra la place de « \(score.title) ». Les repères restent sur la même mesure et l’encre au même endroit de la page : vérifie-les si la mise en page a changé.")
        }
    }

    // MARK: Écrans

    private var homeView: some View {
        Group {
            if wantedText.isEmpty {
                collection(of: .home)
            } else if searchResults.isEmpty {
                ContentUnavailableView.search(text: wantedText)
            } else {
                LibraryCollection(items: searchResults, layout: layout, onReorder: nil)
            }
        }
        .navigationTitle("Mes Partitions")
        .searchable(text: $query, prompt: "Rechercher une partition")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Sauvegarde", systemImage: "externaldrive") {
                    Button("Sauvegarder la bibliothèque…", systemImage: "square.and.arrow.up", action: backUp)
                    Button("Restaurer une sauvegarde…", systemImage: "square.and.arrow.down") {
                        pickFiles(for: .backup)
                    }
                }
            }
            ToolbarItem(placement: .primaryAction) { displayMenu(for: .home) }
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("Nouveau dossier", systemImage: "folder.badge.plus") {
                        editing = .newGroup(isSetlist: false)
                    }
                    Button("Nouvelle liste de concert", systemImage: "music.note.list") {
                        editing = .newGroup(isSetlist: true)
                    }
                    Button("Importer des partitions", systemImage: "arrow.down.document") {
                        pickFiles(for: .scores(nil))
                    }
                } label: {
                    Label("Ajouter", systemImage: "plus")
                }
            }
        }
    }

    @ViewBuilder
    private func destinationView(_ destination: LibraryDestination) -> some View {
        switch destination {
        case .folder(.samples):
            collection(of: .samples)
                .navigationTitle("Exemples")
                .toolbar {
                    ToolbarItem(placement: .primaryAction) { displayMenu(for: .samples) }
                }
        case .folder(.group(let id)):
            if let group = groups.first(where: { $0.persistentModelID == id }) {
                if group.isSetlist {
                    setlistView(group)
                } else {
                    scoreList(title: group.name, group: group)
                }
            } else {
                ContentUnavailableView("Dossier introuvable", systemImage: "folder")
            }
        case .folder:
            scoreList(title: "Sans dossier", group: nil)
        case .score(let reading):
            ScoreReaderView(
                title: reading.score.title, musicXML: reading.score.musicXML, score: reading.score,
                start: reading.start, previous: neighbor(of: reading, by: -1), next: neighbor(of: reading, by: 1)
            )
            .id(reading.score.persistentModelID)
        }
    }

    /// Partition voisine dans la liste de concert. La précédente s'ouvre sur sa dernière page.
    private func neighbor(of reading: Reading, by step: Int) -> ReaderNeighbor? {
        guard let setlist = reading.setlist else { return nil }
        let program = setlist.program
        guard let place = program.firstIndex(of: reading.score), program.indices.contains(place + step) else { return nil }
        let score = program[place + step]
        return ReaderNeighbor(title: score.title) {
            path[path.count - 1] = .score(Reading(score: score, setlist: setlist, start: step > 0 ? .first : .last))
        }
    }

    private func setlistView(_ setlist: ScoreGroup) -> some View {
        Group {
            if setlist.program.isEmpty {
                ContentUnavailableView {
                    Label("Cette liste est vide", systemImage: "music.note.list")
                } description: {
                    Text("Ajoute les partitions du concert, dans l’ordre. Elles restent aussi dans leur dossier.")
                } actions: {
                    Button("Choisir des partitions", systemImage: "plus") { choosingProgram = setlist }
                        .buttonStyle(.bordered)
                }
            } else {
                collection(of: .group(setlist.persistentModelID))
            }
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(setlist.name)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Modifier la liste", systemImage: "pencil") { editing = .group(setlist) }
            }
            ToolbarItem(placement: .primaryAction) { displayMenu(for: .group(setlist.persistentModelID)) }
            ToolbarItem(placement: .primaryAction) {
                Button("Choisir des partitions", systemImage: "plus") { choosingProgram = setlist }
            }
        }
    }

    private func scoreList(title: String, group: ScoreGroup?) -> some View {
        let folder = group.map { LibraryFolder.group($0.persistentModelID) } ?? .ungrouped

        return Group {
            if scores(in: group).isEmpty {
                ContentUnavailableView {
                    Label("Ce dossier est vide", systemImage: "folder")
                } description: {
                    Text("Ajoute une partition MusicXML depuis Fichiers.")
                } actions: {
                    Button("Importer", systemImage: "plus") { pickFiles(for: .scores(group)) }
                        .buttonStyle(.bordered)
                }
            } else {
                collection(of: folder)
            }
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(title)
        .toolbar {
            if let group {
                ToolbarItem(placement: .primaryAction) {
                    Button("Modifier le dossier", systemImage: "pencil") { editing = .group(group) }
                }
            }
            ToolbarItem(placement: .primaryAction) { displayMenu(for: folder) }
            ToolbarItem(placement: .primaryAction) {
                Button("Importer", systemImage: "plus") { pickFiles(for: .scores(group)) }
            }
        }
    }

    private func collection(of folder: LibraryFolder) -> some View {
        let isManual = sort == .manual || setlist(folder) != nil
        return LibraryCollection(
            items: isManual ? manualItems(in: folder) : alphabetical(manualItems(in: folder)),
            layout: layout,
            onReorder: isManual ? { saveOrder($0, in: folder) } : nil
        )
    }

    /// Liste de concert affichée par cet écran. Son ordre est toujours celui du programme.
    private func setlist(_ folder: LibraryFolder) -> ScoreGroup? {
        guard case .group(let id) = folder else { return nil }
        return setlists.first { $0.persistentModelID == id }
    }

    private func displayMenu(for folder: LibraryFolder) -> some View {
        Menu("Affichage", systemImage: layout == .tiles ? "square.grid.2x2" : "list.bullet") {
            Picker("Affichage", selection: $layout) {
                Label("Tuiles", systemImage: "square.grid.2x2").tag(LibraryLayout.tiles)
                Label("Liste compacte", systemImage: "list.bullet").tag(LibraryLayout.compact)
            }
            .pickerStyle(.inline)
            if setlist(folder) == nil {
                Picker("Tri", selection: $sort) {
                    Label("Mon ordre", systemImage: "hand.draw").tag(LibrarySort.manual)
                    Label("Ordre alphabétique", systemImage: "textformat").tag(LibrarySort.alphabetical)
                }
                .pickerStyle(.inline)
            }
            Button("Réorganiser…", systemImage: "arrow.up.arrow.down") {
                if setlist(folder) == nil { sort = .manual }
                reordering = folder
            }
        }
    }

    // MARK: Contenu

    /// Le tri alphabétique ne change que l'affichage : l'ordre choisi à la main reste enregistré.
    private func alphabetical(_ items: [LibraryItem]) -> [LibraryItem] {
        items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private func manualItems(in folder: LibraryFolder) -> [LibraryItem] {
        switch folder {
        case .home: folderItems
        case .samples: orderedSamples.map(item(for:))
        case .ungrouped: scores(in: nil).map { item(for: $0) }
        case .group(let id):
            if let setlist = setlist(folder) {
                setlist.program.map { item(for: $0, in: setlist) }
            } else {
                scores(in: groups.first { $0.persistentModelID == id }).map { item(for: $0) }
            }
        }
    }

    private var wantedText: String { query.trimmingCharacters(in: .whitespaces) }

    /// Cherche dans les titres, les descriptions et les noms de dossier.
    private var searchResults: [LibraryItem] {
        let found = scores.filter { $0.sampleID == nil }.map { score in
            var item = item(for: score)
            let details = [score.group?.name, score.details].compactMap(\.self)
            item.details = details.isEmpty ? nil : details.joined(separator: " · ")
            return item
        } + orderedSamples.map(item(for:))
        return alphabetical(found.filter { "\($0.title) \($0.details ?? "")".localizedStandardContains(wantedText) })
    }

    private var setlistChoices: [SetlistChoice] {
        let own = scores.filter { $0.sampleID == nil }.map { score in
            SetlistChoice(id: score.persistentModelID, title: score.title, details: score.details) { score }
        }
        let samples = orderedSamples.map { sample in
            let saved = scores.first { $0.sampleID == sample.id }
            return SetlistChoice(
                id: saved.map { AnyHashable($0.persistentModelID) } ?? AnyHashable(sample.id),
                title: saved?.title ?? sample.title, details: saved?.details ?? sample.details
            ) { savedScore(for: sample) }
        }
        return (own + samples).sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private func scores(in group: ScoreGroup?) -> [Score] {
        scores.filter { $0.sampleID == nil && $0.group?.persistentModelID == group?.persistentModelID }
    }

    private var folderItems: [LibraryItem] {
        let samples = LibraryItem(
            id: LibraryFolder.samples, title: "Exemples", details: "Partitions de démonstration",
            symbol: "folder.fill", tint: .teal
        ) { path.append(.folder(.samples)) }
        let ungrouped = LibraryItem(
            id: LibraryFolder.ungrouped, title: "Sans dossier", details: "Partitions à classer",
            symbol: "folder.fill", tint: .secondary
        ) { path.append(.folder(.ungrouped)) }

        let all = [(samplesPosition, samples), (ungroupedPosition, ungrouped)]
            + groups.map { ($0.position, item(for: $0)) }
        return all.enumerated()
            .sorted { ($0.element.0, $0.offset) < ($1.element.0, $1.offset) }
            .map(\.element.1)
    }

    private func item(for group: ScoreGroup) -> LibraryItem {
        let folder = LibraryFolder.group(group.persistentModelID)
        return LibraryItem(
            id: folder, title: group.name, details: group.details, cover: group.cover,
            symbol: group.isSetlist ? "music.note.list" : "folder.fill", tint: GroupColor.color(for: group),
            menu: AnyView(Group {
                let kind = group.isSetlist ? "la liste" : "le dossier"
                Button("Modifier \(kind)", systemImage: "pencil") { editing = .group(group) }
                Button("Supprimer \(kind)", systemImage: "trash", role: .destructive) {
                    pendingDeletion = .group(group)
                }
            })
        ) { path.append(.folder(folder)) }
    }

    private func item(for score: Score, in setlist: ScoreGroup? = nil) -> LibraryItem {
        LibraryItem(
            id: score.persistentModelID, title: score.title, details: score.details, cover: score.cover,
            tint: GroupColor.color(for: score.group),
            menu: AnyView(scoreMenu(for: score, in: setlist))
        ) {
            // Au concert, un morceau commence toujours par sa première page.
            path.append(.score(Reading(score: score, setlist: setlist, start: setlist == nil ? .remembered : .first)))
        }
    }

    @ViewBuilder
    private func scoreMenu(for score: Score, in setlist: ScoreGroup?) -> some View {
        Button("Modifier la partition", systemImage: "pencil") { editing = .score(score) }
        if let setlist {
            Button("Retirer de la liste", systemImage: "minus.circle") {
                setlist.setProgram(setlist.program.filter { $0 != score })
                saveLibrary()
            }
        } else {
            if score.sampleID == nil, !folders.isEmpty {
                Menu("Déplacer", systemImage: "folder") {
                    ForEach(folders) { destination in
                        Button(destination.name, systemImage: "folder") { move(score, to: destination) }
                            .disabled(score.group?.persistentModelID == destination.persistentModelID)
                    }
                    if score.group != nil {
                        Button("Sans dossier", systemImage: "folder") { move(score, to: nil) }
                    }
                }
            }
            setlistMenu { score }
            if score.sampleID == nil {
                Button("Remplacer le fichier…", systemImage: "arrow.trianglehead.2.clockwise") {
                    pendingReplacement = score
                }
                Button("Exporter le MusicXML…", systemImage: "square.and.arrow.up") {
                    exported = ExportedFile(name: score.title, type: .musicXML, data: score.musicXML)
                }
                Button("Supprimer la partition", systemImage: "trash", role: .destructive) {
                    pendingDeletion = .score(score)
                }
            }
        }
    }

    /// `score` n'est demandé qu'au toucher : un exemple jamais ouvert n'a pas encore de copie locale.
    @ViewBuilder
    private func setlistMenu(for score: @escaping () -> Score?) -> some View {
        if !setlists.isEmpty {
            Menu("Ajouter à une liste", systemImage: "music.note.list") {
                ForEach(setlists) { setlist in
                    Button(setlist.name, systemImage: "music.note.list") {
                        guard let score = score(), !setlist.program.contains(score) else { return }
                        setlist.setProgram(setlist.program + [score])
                        saveLibrary()
                    }
                }
            }
        }
    }

    private var orderedSamples: [SampleScore] {
        let order = sampleOrder.split(separator: ",").map(String.init)
        // Un exemple ajouté depuis le dernier rangement se place à la fin.
        return Self.samples.enumerated()
            .sorted {
                (order.firstIndex(of: $0.element.id) ?? .max, $0.offset)
                    < (order.firstIndex(of: $1.element.id) ?? .max, $1.offset)
            }
            .map(\.element)
    }

    private func item(for sample: SampleScore) -> LibraryItem {
        let saved = scores.first { $0.sampleID == sample.id }
        return LibraryItem(
            id: sample.id, title: saved?.title ?? sample.title, details: saved?.details ?? sample.details,
            cover: saved?.cover, tint: .teal,
            menu: AnyView(Group {
                Button("Modifier la partition", systemImage: "pencil") {
                    if let score = savedScore(for: sample) { editing = .score(score) }
                }
                setlistMenu { savedScore(for: sample) }
            })
        ) {
            if let score = savedScore(for: sample) { path.append(.score(Reading(score: score))) }
        }
    }

    // MARK: Actions

    private func saveOrder(_ items: [LibraryItem], in folder: LibraryFolder) {
        if folder == .samples {
            sampleOrder = items.compactMap { $0.id.base as? String }.joined(separator: ",")
            return
        }
        if let setlist = setlist(folder) {
            let program = setlist.program
            setlist.setProgram(items.compactMap { item in program.first { AnyHashable($0.persistentModelID) == item.id } })
            saveLibrary()
            return
        }
        for (position, item) in items.enumerated() {
            switch item.id.base {
            case LibraryFolder.samples as LibraryFolder: samplesPosition = position
            case LibraryFolder.ungrouped as LibraryFolder: ungroupedPosition = position
            case LibraryFolder.group(let id) as LibraryFolder:
                groups.first { $0.persistentModelID == id }?.position = position
            case let id as PersistentIdentifier:
                scores.first { $0.persistentModelID == id }?.position = position
            default: break
            }
        }
        saveLibrary()
    }

    private func move(_ score: Score, to group: ScoreGroup?) {
        score.position = firstPosition(in: group)
        score.group = group
        saveLibrary()
    }

    /// Une partition qui arrive dans un dossier passe en tête, sans déranger l'ordre des autres.
    private func firstPosition(in group: ScoreGroup?) -> Int {
        (scores(in: group).map(\.position).min() ?? 1) - 1
    }

    /// Copie locale d'un exemple, créée au premier accès pour conserver ses annotations.
    private func savedScore(for sample: SampleScore) -> Score? {
        if let score = scores.first(where: { $0.sampleID == sample.id }) {
            if score.details == nil { score.details = sample.details }
            return score
        }
        do {
            guard let url = Bundle.main.url(forResource: sample.id, withExtension: "musicxml") else {
                throw CocoaError(.fileNoSuchFile)
            }
            let score = Score(title: sample.title, musicXML: try Data(contentsOf: url))
            score.sampleID = sample.id
            score.details = sample.details
            modelContext.insert(score)
            return saveLibrary() ? score : nil
        } catch {
            notice = error.localizedDescription
            return nil
        }
    }

    private func saveEditor(
        _ editor: TileEditor, title: String, details: String?, color: GroupColor, cover: Data?
    ) -> Bool {
        switch editor {
        case .newGroup(let isSetlist):
            let group = ScoreGroup(name: title, colorName: color.rawValue, isSetlist: isSetlist)
            group.details = details
            group.cover = cover
            group.position = ([samplesPosition, ungroupedPosition] + groups.map(\.position)).max()! + 1
            modelContext.insert(group)
        case .group(let group):
            group.name = title
            group.colorName = color.rawValue
            group.details = details
            group.cover = cover
        case .score(let score):
            score.title = title
            score.details = details
            score.cover = cover
        }
        return saveLibrary()
    }

    private func delete(_ deletion: Deletion) {
        switch deletion {
        case .group(let group):
            for score in scores where score.group?.persistentModelID == group.persistentModelID {
                score.group = nil
            }
            modelContext.delete(group)
        case .score(let score):
            modelContext.delete(score)
        }
        saveLibrary()
    }

    // MARK: Fichiers

    private func pickFiles(for request: FileRequest) {
        fileRequest = request
        isPickingFile = true
    }

    private func receiveFiles(_ result: Result<[URL], Error>) {
        do {
            let urls = try result.get()
            guard let first = urls.first else { return }
            switch fileRequest {
            case .scores(let group):
                Task {
                    let imported = await importScores(from: urls, into: group)
                    // Depuis l'accueil, montre où les partitions sont arrivées.
                    if !imported.isEmpty, path.isEmpty { path.append(.folder(.ungrouped)) }
                }
            case .replacement(let score): replaceFile(of: score, with: first)
            case .backup: restore(from: first)
            }
        } catch {
            notice = error.localizedDescription
        }
    }

    /// Fichier ouvert depuis Fichiers, Mail ou AirDrop.
    private func open(_ url: URL) {
        if url.pathExtension.lowercased() == UTType.libraryBackup.preferredFilenameExtension {
            restore(from: url)
            discardInboxCopy(url)
            return
        }
        Task {
            let imported = await importScores(from: [url], into: nil)
            discardInboxCopy(url)
            if let score = imported.first {
                path = [.folder(.ungrouped), .score(Reading(score: score))]
            }
        }
    }

    /// Mail et AirDrop déposent une copie dans `Documents/Inbox`, inutile une fois lue.
    private func discardInboxCopy(_ url: URL) {
        let inbox = URL.documentsDirectory.appending(path: "Inbox").resolvingSymlinksInPath()
        if url.resolvingSymlinksInPath().deletingLastPathComponent().pathComponents == inbox.pathComponents {
            try? FileManager.default.removeItem(at: url)
        }
    }

    /// Importe chaque fichier lisible, dans l'ordre choisi, et signale les autres.
    private func importScores(from urls: [URL], into group: ScoreGroup?) async -> [Score] {
        isWorking = true
        defer { isWorking = false }
        var imported: [Score] = []
        var failures: [String] = []
        for url in urls {
            do {
                let data = try await MusicXMLImport.read(from: url)
                imported.append(Score(title: url.deletingPathExtension().lastPathComponent, musicXML: data))
            } catch {
                failures.append(urls.count == 1
                    ? error.localizedDescription
                    : "« \(url.lastPathComponent) » : \(error.localizedDescription)")
            }
        }
        let first = firstPosition(in: group) - imported.count + 1
        for (rank, score) in imported.enumerated() {
            modelContext.insert(score)
            score.position = first + rank
            score.group = group
        }
        if !imported.isEmpty, !saveLibrary() { return [] }
        if !failures.isEmpty { notice = failures.joined(separator: "\n\n") }
        return imported
    }

    private func replaceFile(of score: Score, with url: URL) {
        Task {
            isWorking = true
            defer { isWorking = false }
            do {
                score.musicXML = try await MusicXMLImport.read(from: url)
                saveLibrary()
            } catch {
                notice = error.localizedDescription
            }
        }
    }

    private func backUp() {
        do {
            let day = Date.now.formatted(.iso8601.year().month().day())
            let data = try LibraryBackup(of: modelContext).data()
            exported = ExportedFile(name: "Mes Partitions \(day)", type: .libraryBackup, data: data)
        } catch {
            notice = error.localizedDescription
        }
    }

    private func restore(from url: URL) {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        do {
            let added = try LibraryBackup(data: Data(contentsOf: url)).restore(into: modelContext)
            guard saveLibrary() else { return }
            notice = switch added {
            case 0: "Sauvegarde lue. Toutes ses partitions étaient déjà là."
            case 1: "Sauvegarde restaurée : 1 partition ajoutée."
            default: "Sauvegarde restaurée : \(added) partitions ajoutées."
            }
        } catch {
            modelContext.rollback()
            notice = error.localizedDescription
        }
    }

    @discardableResult
    private func saveLibrary() -> Bool {
        do {
            try modelContext.save()
            return true
        } catch {
            modelContext.rollback()
            notice = error.localizedDescription
            return false
        }
    }
}

private struct SampleScore: Identifiable {
    let id: String
    let title: String
    let details: String
}

private enum LibraryDestination: Hashable {
    case folder(LibraryFolder)
    case score(Reading)
}

/// Partition ouverte, et la liste de concert d'où elle vient.
private struct Reading: Hashable {
    let score: Score
    var setlist: ScoreGroup?
    var start = StartPage.remembered
}

/// Ce que le sélecteur de fichiers doit rapporter.
private enum FileRequest {
    case scores(ScoreGroup?)
    case replacement(Score)
    case backup

    var types: [UTType] {
        if case .backup = self { [.libraryBackup] } else { MusicXMLImport.types }
    }

    var allowsSeveralFiles: Bool {
        if case .scores = self { true } else { false }
    }
}

private enum Deletion {
    case group(ScoreGroup)
    case score(Score)

    var title: String {
        switch self {
        case .group(let group): "Supprimer « \(group.name) » ?"
        case .score(let score): "Supprimer « \(score.title) » ?"
        }
    }

    var message: String {
        switch self {
        case .group(let group) where group.isSetlist: "Ses partitions restent dans la bibliothèque."
        case .group: "Ses partitions seront conservées dans « Sans dossier »."
        case .score: "La partition et ses annotations seront effacées de cet iPad."
        }
    }
}

private enum GroupColor: String, CaseIterable, Identifiable {
    case teal, blue, violet, orange, rose

    var id: Self { self }

    var label: String {
        switch self {
        case .teal: "Sarcelle"
        case .blue: "Bleu"
        case .violet: "Violet"
        case .orange: "Orange"
        case .rose: "Rose"
        }
    }

    var tint: Color {
        switch self {
        case .teal: .teal
        case .blue: .blue
        case .violet: .purple
        case .orange: .orange
        case .rose: .pink
        }
    }

    static func color(for group: ScoreGroup?) -> Color {
        guard let group, let choice = Self(rawValue: group.colorName) else { return .secondary }
        return choice.tint
    }
}

private enum TileEditor: Identifiable {
    case newGroup(isSetlist: Bool)
    case group(ScoreGroup)
    case score(Score)

    var id: String {
        switch self {
        case .newGroup(let isSetlist): "newGroup-\(isSetlist)"
        case .group(let group): "group-\(group.persistentModelID)"
        case .score(let score): "score-\(score.persistentModelID)"
        }
    }
}

private struct TileForm: View {
    @Environment(\.dismiss) private var dismiss
    @State private var title: String
    @State private var details: String
    @State private var color: GroupColor
    @State private var cover: Data?
    @State private var photo: PhotosPickerItem?
    @State private var isLoadingCover = false
    @State private var coverError = false

    private let editor: TileEditor
    private let onSave: (String, String?, GroupColor, Data?) -> Bool

    init(editor: TileEditor, onSave: @escaping (String, String?, GroupColor, Data?) -> Bool) {
        self.editor = editor
        self.onSave = onSave

        switch editor {
        case .newGroup:
            _title = State(initialValue: "")
            _details = State(initialValue: "")
            _color = State(initialValue: .teal)
            _cover = State(initialValue: nil)
        case .group(let group):
            _title = State(initialValue: group.name)
            _details = State(initialValue: group.details ?? "")
            _color = State(initialValue: GroupColor(rawValue: group.colorName) ?? .teal)
            _cover = State(initialValue: group.cover)
        case .score(let score):
            _title = State(initialValue: score.title)
            _details = State(initialValue: score.details ?? "")
            _color = State(initialValue: .teal)
            _cover = State(initialValue: score.cover)
        }
    }

    private var heading: String {
        switch editor {
        case .newGroup(let isSetlist): isSetlist ? "Nouvelle liste de concert" : "Nouveau dossier"
        case .group(let group): group.isSetlist ? "Modifier la liste" : "Modifier le dossier"
        case .score: "Modifier la partition"
        }
    }

    private var trimmedTitle: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Titre", text: $title)
                    TextField("Description (facultative)", text: $details, axis: .vertical)
                        .lineLimit(2...4)
                    if case .score = editor {
                        EmptyView()
                    } else {
                        Picker("Couleur", selection: $color) {
                            ForEach(GroupColor.allCases) { choice in
                                Label {
                                    Text(choice.label)
                                } icon: {
                                    Image(systemName: "circle.fill").foregroundStyle(choice.tint)
                                }
                                .tag(choice)
                            }
                        }
                    }
                }
                Section("Couverture") {
                    if let cover, let image = UIImage(data: cover) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 160)
                            .accessibilityLabel("Image de couverture")
                    }
                    let pickerTitle = cover == nil ? "Choisir une image" : "Changer l’image"
                    PhotosPicker(selection: $photo, matching: .images) {
                        Label(pickerTitle, systemImage: "photo")
                    }
                    if isLoadingCover {
                        ProgressView("Chargement de l’image")
                    }
                    if cover != nil {
                        Button("Retirer l’image", role: .destructive) {
                            photo = nil
                            cover = nil
                            isLoadingCover = false
                        }
                    }
                }
            }
            .navigationTitle(heading)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        let trimmedDetails = details.trimmingCharacters(in: .whitespacesAndNewlines)
                        if onSave(trimmedTitle, trimmedDetails.isEmpty ? nil : trimmedDetails, color, cover) {
                            dismiss()
                        }
                    }
                    .disabled(trimmedTitle.isEmpty || isLoadingCover)
                }
            }
            .onChange(of: photo) { _, item in
                isLoadingCover = item != nil
            }
            .task(id: photo) {
                guard let photo else { return }
                do {
                    guard let data = try await photo.loadTransferable(type: Data.self),
                          let thumbnail = await Self.makeCover(from: data) else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    if !Task.isCancelled {
                        cover = thumbnail
                        isLoadingCover = false
                    }
                } catch {
                    if !Task.isCancelled {
                        coverError = true
                        isLoadingCover = false
                    }
                }
            }
            .alert("Image illisible", isPresented: $coverError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Choisis une autre image dans Photos.")
            }
        }
    }

    private nonisolated static func makeCover(from data: Data) async -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 1200
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let output = CFDataCreateMutable(nil, 0),
              let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }

        CGImageDestinationAddImage(destination, image, [
            kCGImageDestinationLossyCompressionQuality: 0.85
        ] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? output as Data : nil
    }
}
