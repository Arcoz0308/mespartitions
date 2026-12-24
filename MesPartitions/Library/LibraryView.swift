import ImageIO
import PhotosUI
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct LibraryView: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Score.importedAt, order: .reverse) private var scores: [Score]
    @Query(sort: \ScoreGroup.name) private var groups: [ScoreGroup]

    @State private var path: [LibraryDestination] = []
    @State private var importGroup: ScoreGroup?
    @State private var isImporting = false
    @State private var editing: TileEditor?
    @State private var libraryError: String?
    @State private var pendingDeletion: Deletion?

    private static let samples = [
        SampleScore(id: "BWV269", title: "Aus meines Herzens Grunde", details: "J. S. Bach · SATB"),
        SampleScore(id: "AmazingGrace", title: "Amazing Grace", details: "SATB · Paroles en anglais"),
        SampleScore(id: "StilleNacht", title: "Stille Nacht", details: "SATB · Paroles en allemand"),
        SampleScore(id: "OComeAllYeFaithful", title: "O Come, All Ye Faithful", details: "SATB · Paroles en anglais"),
        SampleScore(id: "EtudePupitres", title: "Étude de pupitres", details: "Quatre portées · Triolets"),
        SampleScore(id: "Exemple", title: "Exemple choral", details: "Ténor, baryton et basse sur une portée")
    ]
    private static let allowedTypes: [UTType] = [
        UTType(importedAs: "com.recordare.musicxml.uncompressed", conformingTo: .xml),
        .xml
    ]
    private static let columns = [
        GridItem(.flexible(minimum: 0), spacing: 16),
        GridItem(.flexible(minimum: 0))
    ]

    var body: some View {
        NavigationStack(path: $path) {
            folderGrid
                .navigationDestination(for: LibraryDestination.self) { destination in
                    destinationView(destination)
                }
                .sheet(item: $editing) { editor in
                    TileForm(editor: editor) { title, details, color, cover in
                        saveEditor(editor, title: title, details: details, color: color, cover: cover)
                    }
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
    }

    private var folderGrid: some View {
        tileGrid {
            folderLink(.samples, title: "Exemples", details: "Partitions de démonstration", tint: .teal)
            folderLink(.ungrouped, title: "Sans dossier", details: "Partitions à classer", tint: .secondary)
            ForEach(groups) { group in
                folderLink(
                    .group(group.persistentModelID),
                    title: group.name,
                    details: group.details,
                    cover: group.cover,
                    tint: GroupColor.color(for: group)
                )
                .contextMenu {
                    Button("Modifier le dossier", systemImage: "pencil") { editing = .group(group) }
                    Button("Supprimer le dossier", systemImage: "trash", role: .destructive) {
                        pendingDeletion = .group(group)
                    }
                }
            }
        }
        .navigationTitle("Mes Partitions")
        .toolbar {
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

    private func folderLink(
        _ folder: LibraryDestination, title: String, details: String?, cover: Data? = nil, tint: Color
    ) -> some View {
        NavigationLink(value: folder) {
            LibraryTile(title: title, details: details, cover: cover, symbol: "folder.fill", tint: tint)
        }
        .buttonStyle(.plain)
    }

    private func tileGrid(@ViewBuilder content: () -> some View) -> some View {
        ScrollView {
            LazyVGrid(columns: Self.columns, spacing: 16, content: content)
                .padding(24)
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
    }

    @ViewBuilder
    private func destinationView(_ destination: LibraryDestination) -> some View {
        switch destination {
        case .samples:
            tileGrid {
                ForEach(Self.samples) { sample in
                    Button {
                        openSample(sample)
                    } label: {
                        LibraryTile(title: sample.title, details: sample.details, tint: .teal)
                    }
                    .buttonStyle(.plain)
                }
            }
            .navigationTitle("Exemples")
        case .ungrouped:
            scoreGrid(title: "Sans dossier", group: nil)
        case .group(let id):
            if let group = groups.first(where: { $0.persistentModelID == id }) {
                scoreGrid(title: group.name, group: group)
            } else {
                ContentUnavailableView("Dossier introuvable", systemImage: "folder")
            }
        case .score(let score):
            ScoreReaderView(title: score.title, musicXML: score.musicXML, score: score)
                .id(score.persistentModelID)
        }
    }

    private func scoreGrid(title: String, group: ScoreGroup?) -> some View {
        let groupID = group?.persistentModelID
        let displayedScores = scores.filter { $0.sampleID == nil && $0.group?.persistentModelID == groupID }

        return Group {
            if displayedScores.isEmpty {
                ContentUnavailableView {
                    Label("Ce dossier est vide", systemImage: "folder")
                } description: {
                    Text("Ajoute une partition MusicXML depuis Fichiers.")
                } actions: {
                    Button("Importer", systemImage: "plus") { beginImport(into: group) }
                        .buttonStyle(.bordered)
                }
            } else {
                tileGrid {
                    ForEach(displayedScores) { score in
                        NavigationLink(value: LibraryDestination.score(score)) {
                            LibraryTile(
                                title: score.title, details: score.details, cover: score.cover,
                                tint: GroupColor.color(for: group)
                            )
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Modifier la partition", systemImage: "pencil") { editing = .score(score) }
                            if !groups.isEmpty {
                                Menu("Déplacer", systemImage: "folder") {
                                    ForEach(groups) { destination in
                                        Button(destination.name, systemImage: "folder") {
                                            score.group = destination
                                            saveLibrary()
                                        }
                                        .disabled(groupID == destination.persistentModelID)
                                    }
                                    if groupID != nil {
                                        Button("Sans dossier", systemImage: "folder") {
                                            score.group = nil
                                            saveLibrary()
                                        }
                                    }
                                }
                            }
                            Button("Supprimer la partition", systemImage: "trash", role: .destructive) {
                                pendingDeletion = .score(score)
                            }
                        }
                    }
                }
            }
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Importer", systemImage: "plus") { beginImport(into: group) }
            }
        }
    }

    private func openSample(_ sample: SampleScore) {
        if let score = scores.first(where: { $0.sampleID == sample.id }) {
            path.append(.score(score))
            return
        }
        do {
            guard let url = Bundle.main.url(forResource: sample.id, withExtension: "musicxml") else {
                throw CocoaError(.fileNoSuchFile)
            }
            let score = Score(title: sample.title, musicXML: try Data(contentsOf: url))
            score.sampleID = sample.id
            modelContext.insert(score)
            if saveLibrary() {
                path.append(.score(score))
            }
        } catch {
            libraryError = error.localizedDescription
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
    case samples
    case ungrouped
    case group(PersistentIdentifier)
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
        case .score: "La partition et ses notes de prononciation seront effacées de cet iPad."
        }
    }
}

private struct LibraryTile: View {
    let title: String
    var details: String? = nil
    var cover: Data? = nil
    var symbol = "music.note"
    let tint: Color

    var body: some View {
        RoundedRectangle(cornerRadius: 20)
            .fill(.background)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    let artworkHeight = geometry.size.height * 0.63
                    VStack(alignment: .leading, spacing: 0) {
                        artwork(width: geometry.size.width, height: artworkHeight)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(title)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .layoutPriority(1)
                            if let details {
                                Text(details)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    }
                }
            }
            .clipShape(.rect(cornerRadius: 20))
            .contentShape(.rect(cornerRadius: 20))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(title)
            .accessibilityHint(details ?? "")
    }

    @ViewBuilder
    private func artwork(width: CGFloat, height: CGFloat) -> some View {
        if let cover, let image = UIImage(data: cover) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
                .frame(width: width, height: height)
                .clipped()
                .accessibilityHidden(true)
        } else {
            Rectangle()
                .fill(tint.opacity(0.14))
                .frame(width: width, height: height)
                .overlay {
                    Image(systemName: symbol)
                        .font(.system(size: min(68, height * 0.34), weight: .medium))
                        .foregroundStyle(tint)
                }
                .accessibilityHidden(true)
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
