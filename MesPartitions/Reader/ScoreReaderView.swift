import SwiftData
import SwiftUI

/// Tracé reliant les notes de la voix choisie. Les valeurs brutes sont celles de `reader.js`.
enum GuideStyle: String, CaseIterable, Identifiable {
    case gray, color, none

    var id: Self { self }

    var name: String {
        switch self {
        case .gray: "Guide gris"
        case .color: "Guide en couleur"
        case .none: "Sans guide"
        }
    }
}

struct ScoreReaderView: View {
    let title: String
    let musicXML: Data?
    var score: Score? = nil

    @Environment(\.modelContext) private var modelContext
    @AppStorage("guideStyle") private var guideStyle = GuideStyle.gray
    @AppStorage("showsMeasureNumbers") private var showsMeasureNumbers = false
    @State private var reader = ReaderController()
    @State private var isShowingMarks = false

    var body: some View {
        Group {
            if let musicXML {
                ScorePageView(
                    reader: reader,
                    title: title,
                    musicXML: musicXML,
                    display: ReaderDisplay(
                        voiceID: score?.voiceID,
                        guideStyle: guideStyle,
                        showsMeasureNumbers: showsMeasureNumbers,
                        marks: displayedMarks
                    )
                )
                .opacity(reader.loadError == nil ? 1 : 0)
                .overlay {
                    if let loadError = reader.loadError {
                        ContentUnavailableView(
                            "Partition illisible",
                            systemImage: "exclamationmark.triangle",
                            description: Text(loadError)
                        )
                    } else if reader.isLoading {
                        ProgressView("Chargement de la partition")
                    }
                }
            } else {
                ContentUnavailableView("Partition introuvable", systemImage: "music.note")
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .background { pedalShortcuts }
        .sheet(item: $reader.markRequest) { request in
            if let score {
                NavigationStack {
                    switch request {
                    case .add(let measure):
                        MarkEditor(score: score, measures: reader.measures, measure: measure)
                    case .edit(let id):
                        if let mark = score.marks.first(where: { $0.id == id }) {
                            MarkEditor(score: score, measures: reader.measures, measure: mark.measure, mark: mark)
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarLeading) {
                pageControls
            }
            ToolbarItem(placement: .primaryAction) {
                Toggle("Numéros de mesure", systemImage: "number", isOn: $showsMeasureNumbers)
                    .disabled(reader.measures.isEmpty)
            }
            if let score {
                ToolbarItem(placement: .primaryAction) {
                    voiceMenu(for: score)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button("Repères", systemImage: "bookmark") {
                        isShowingMarks = true
                    }
                    .disabled(reader.measures.isEmpty)
                    .popover(isPresented: $isShowingMarks) {
                        MarksPanel(score: score, reader: reader)
                    }
                }
            }
        }
    }

    private var displayedMarks: [DisplayedMark] {
        (score?.marks ?? [])
            .sorted { ($0.measure, $0.id.uuidString) < ($1.measure, $1.id.uuidString) }
            .map { DisplayedMark(id: $0.id, measure: $0.measure, text: $0.text, destination: $0.destination) }
    }

    @ViewBuilder
    private var pageControls: some View {
        Button("Page précédente", systemImage: "chevron.left") { reader.turnPage(by: -1) }
            .keyboardShortcut(.leftArrow, modifiers: [])
            .disabled(reader.page == 0)
        Menu {
            Picker("Page", selection: Binding(get: { reader.page }, set: { reader.go(toPage: $0) })) {
                ForEach(0..<reader.pageCount, id: \.self) { page in
                    Text("Page \(page + 1)").tag(page)
                }
            }
        } label: {
            Text("\(reader.page + 1) / \(max(1, reader.pageCount))")
                .monospacedDigit()
        }
        .accessibilityLabel("Page \(reader.page + 1) sur \(max(1, reader.pageCount))")
        .disabled(reader.pageCount < 2)
        Button("Page suivante", systemImage: "chevron.right") { reader.turnPage(by: 1) }
            .keyboardShortcut(.rightArrow, modifiers: [])
            .disabled(reader.page + 1 >= reader.pageCount)
    }

    /// Les pédales Bluetooth se présentent comme un clavier : flèches ou touches de page.
    private var pedalShortcuts: some View {
        Group {
            Button("") { reader.turnPage(by: -1) }.keyboardShortcut(.pageUp, modifiers: [])
            Button("") { reader.turnPage(by: 1) }.keyboardShortcut(.pageDown, modifiers: [])
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    private func voiceMenu(for score: Score) -> some View {
        let selected = reader.voices.first { $0.id == score.voiceID }

        return Menu {
            Picker("Ma voix", selection: Binding(
                get: { selected?.id },
                set: { choice in
                    score.voiceID = choice
                    try? modelContext.save()
                }
            )) {
                Text("Toutes les voix").tag(String?.none)
                ForEach(reader.voices) { voice in
                    Text(voice.name).tag(Optional(voice.id))
                }
            }
            .pickerStyle(.inline)

            Picker("Guide", selection: $guideStyle) {
                ForEach(GuideStyle.allCases) { style in
                    Text(style.name).tag(style)
                }
            }
            .pickerStyle(.inline)
            .disabled(selected == nil)
        } label: {
            HStack(spacing: 6) {
                Image(systemName: selected == nil ? "person.wave.2" : "person.wave.2.fill")
                Text(selected?.name ?? "Ma voix")
            }
        }
        .disabled(reader.voices.isEmpty)
    }
}
