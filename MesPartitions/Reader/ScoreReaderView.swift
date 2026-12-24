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
    @State private var isShowingPronunciation = false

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
                        showsMeasureNumbers: showsMeasureNumbers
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
                    Button("Prononciation", systemImage: "text.bubble") {
                        isShowingPronunciation = true
                    }
                    .sheet(isPresented: $isShowingPronunciation) {
                        PronunciationView(score: score)
                    }
                }
            }
        }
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

private struct PronunciationView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext
    let score: Score

    @State private var draft = ""
    @State private var saveError: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextEditor(text: $draft)
                        .frame(minHeight: 160)
                        .accessibilityLabel("Notes de prononciation")
                } footer: {
                    Text("Note la mesure et les sons qui te servent de repères.")
                }
            }
            .navigationTitle("Prononciation")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer", action: save)
                }
            }
            .onAppear { draft = score.pronunciation }
            .alert(
                "Annotation non enregistrée",
                isPresented: Binding(
                    get: { saveError != nil },
                    set: { if !$0 { saveError = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(saveError ?? "")
            }
        }
    }

    private func save() {
        score.pronunciation = draft
        do {
            try modelContext.save()
            dismiss()
        } catch {
            modelContext.rollback()
            saveError = error.localizedDescription
        }
    }
}
