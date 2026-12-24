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
    @State private var importGroup: ScoreGroup?
    @State private var isImporting = false
    @State private var editing: TileEditor?
    @State private var libraryError: String?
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
    private static let allowedTypes: [UTType] = [
        UTType(importedAs: "com.recordare.musicxml.uncompressed", conformingTo: .xml),
        .xml
    ]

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
        .fileImporter(isPresented: $isImporting, allowedContentTypes: Self.allowedTypes) {
            importScore($0)
        }
        .alert(
            "Bibliothèque",
            isPresented: Binding(
                get: { libraryError != nil },
                set: { if !$0 { libraryError = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(libraryError ?? "")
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
    }

    // MARK: Écrans

    private var homeView: some View {
        collection(of: .home)
            .navigationTitle("Mes Partitions")
            .toolbar {
                ToolbarItem(placement: .primaryAction) { displayMenu(for: .home) }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button("Nouveau dossier", systemImage: "folder.badge.plus") {
                            editing = .newGroup
                        }
                        Button("Importer une partition", systemImage: "arrow.down.document") {
                            beginImport(into: nil)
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
                scoreList(title: group.name, group: group)
            } else {
                ContentUnavailableView("Dossier introuvable", systemImage: "folder")
            }
        case .folder:
            scoreList(title: "Sans dossier", group: nil)
        case .score(let score):
            ScoreReaderView(title: score.title, musicXML: score.musicXML, score: score)
                .id(score.persistentModelID)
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
                    Button("Importer", systemImage: "plus") { beginImport(into: group) }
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
                Button("Importer", systemImage: "plus") { beginImport(into: group) }
            }
        }
    }

    private func collection(of folder: LibraryFolder) -> some View {
        LibraryCollection(
            items: sorted(manualItems(in: folder)),
            layout: layout,
            onReorder: sort == .manual ? { saveOrder($0, in: folder) } : nil
        )
    }

    private func displayMenu(for folder: LibraryFolder) -> some View {
        Menu("Affichage", systemImage: layout == .tiles ? "square.grid.2x2" : "list.bullet") {
            Picker("Affichage", selection: $layout) {
                Label("Tuiles", systemImage: "square.grid.2x2").tag(LibraryLayout.tiles)
                Label("Liste compacte", systemImage: "list.bullet").tag(LibraryLayout.compact)
            }
            .pickerStyle(.inline)
            Picker("Tri", selection: $sort) {
                Label("Mon ordre", systemImage: "hand.draw").tag(LibrarySort.manual)
                Label("Ordre alphabétique", systemImage: "textformat").tag(LibrarySort.alphabetical)
            }
            .pickerStyle(.inline)
            Button("Réorganiser…", systemImage: "arrow.up.arrow.down") {
                sort = .manual
                reordering = folder
            }
        }
    }

    // MARK: Contenu

    /// Le tri alphabétique ne change que l'affichage : l'ordre choisi à la main reste enregistré.
    private func sorted(_ items: [LibraryItem]) -> [LibraryItem] {
        guard sort == .alphabetical else { return items }
        return items.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    private func manualItems(in folder: LibraryFolder) -> [LibraryItem] {
        switch folder {
        case .home: folderItems
        case .samples: orderedSamples.map(item(for:))
        case .ungrouped: scores(in: nil).map(item(for:))
        case .group(let id): scores(in: groups.first { $0.persistentModelID == id }).map(item(for:))
        }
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
            symbol: "folder.fill", tint: GroupColor.color(for: group),
            menu: AnyView(Group {
                Button("Modifier le dossier", systemImage: "pencil") { editing = .group(group) }
                Button("Supprimer le dossier", systemImage: "trash", role: .destructive) {
                    pendingDeletion = .group(group)
                }
            })
        ) { path.append(.folder(folder)) }
    }

    private func item(for score: Score) -> LibraryItem {
        LibraryItem(
            id: score.persistentModelID, title: score.title, details: score.details, cover: score.cover,
            tint: GroupColor.color(for: score.group),
            menu: AnyView(scoreMenu(for: score))
        ) { path.append(.score(score)) }
    }

    @ViewBuilder
    private func scoreMenu(for score: Score) -> some View {
        Button("Modifier la partition", systemImage: "pencil") { editing = .score(score) }
        if !groups.isEmpty {
            Menu("Déplacer", systemImage: "folder") {
                ForEach(groups) { destination in
                    Button(destination.name, systemImage: "folder") { move(score, to: destination) }
                        .disabled(score.group?.persistentModelID == destination.persistentModelID)
                }
                if score.group != nil {
                    Button("Sans dossier", systemImage: "folder") { move(score, to: nil) }
                }
            }
        }
        Button("Supprimer la partition", systemImage: "trash", role: .destructive) {
            pendingDeletion = .score(score)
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
            menu: AnyView(Button("Modifier la partition", systemImage: "pencil") {
                if let score = savedScore(for: sample) { editing = .score(score) }
            })
        ) {
            if let score = savedScore(for: sample) { path.append(.score(score)) }
        }
    }

    // MARK: Actions

    private func saveOrder(_ items: [LibraryItem], in folder: LibraryFolder) {
        if folder == .samples {
            sampleOrder = items.compactMap { $0.id.base as? String }.joined(separator: ",")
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
            libraryError = error.localizedDescription
            return nil
        }
    }

    private func saveEditor(
        _ editor: TileEditor, title: String, details: String?, color: GroupColor, cover: Data?
    ) -> Bool {
        switch editor {
        case .newGroup:
            let group = ScoreGroup(name: title, colorName: color.rawValue)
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

    private func beginImport(into group: ScoreGroup?) {
        importGroup = group
        isImporting = true
    }

    private func importScore(_ result: Result<URL, Error>) {
        defer { importGroup = nil }
        do {
            let url = try result.get()
            let data = try MusicXMLImport.read(from: url)
            let score = Score(title: url.deletingPathExtension().lastPathComponent, musicXML: data)
            score.position = firstPosition(in: importGroup)
            score.group = importGroup
            modelContext.insert(score)
            saveLibrary()
        } catch {
            libraryError = error.localizedDescription
        }
    }

    @discardableResult
    private func saveLibrary() -> Bool {
        do {
            try modelContext.save()
            return true
        } catch {
            modelContext.rollback()
            libraryError = error.localizedDescription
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
    case score(Score)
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
    case newGroup
    case group(ScoreGroup)
    case score(Score)

    var id: String {
        switch self {
        case .newGroup: "newGroup"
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
        case .newGroup: "Nouveau dossier"
        case .group: "Modifier le dossier"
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
