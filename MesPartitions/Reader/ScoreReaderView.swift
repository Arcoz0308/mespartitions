import AVFoundation
import PencilKit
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
    @State private var player = VoicePlayer()
    @State private var isListening = false
    @State private var isShowingMarks = false
    @State private var inkError: String?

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
                    ),
                    loadDrawings: loadDrawings,
                    onDraw: { page, drawing in save(drawing, onPage: page) }
                )
                .ignoresSafeArea(.keyboard)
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
        .overlay(alignment: .bottom) {
            if isListening {
                PlayerBar(
                    player: player,
                    voiceName: selectedVoice?.name ?? "Toutes les voix",
                    measureNumber: player.measure.map { reader.measures[$0].number },
                    onPlay: resume,
                    onRestart: { player.play(from: 0) },
                    onClose: stopListening
                )
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: isListening)
        .onChange(of: player.measure) { previous, measure in reader.follow(measure, after: previous) }
        .onChange(of: score?.voiceID) { if isListening { loadVoice() } }
        .onChange(of: reader.isAnnotating) { _, isAnnotating in if isAnnotating { stopListening() } }
        .onReceive(NotificationCenter.default.publisher(for: AVAudioSession.routeChangeNotification)) { change in
            // Écouteurs débranchés : ne pas continuer sur le haut-parleur.
            let reason = change.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                Task { @MainActor in player.pause() }
            }
        }
        .onDisappear(perform: stopListening)
        .alert("Écoute impossible", isPresented: Binding(
            get: { player.error != nil }, set: { if !$0 { player.error = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(player.error ?? "")
        }
        .saveErrorAlert($inkError)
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
            ToolbarItem(placement: .primaryAction) {
                Toggle("Écouter", systemImage: "pianokeys", isOn: Binding(
                    get: { isListening }, set: { $0 ? startListening() : stopListening() }
                ))
                .disabled(reader.measures.isEmpty)
            }
            if let score {
                ToolbarItem(placement: .primaryAction) {
                    Toggle("Annoter", systemImage: "pencil.tip.crop.circle", isOn: $reader.isAnnotating)
                        .disabled(reader.measures.isEmpty)
                }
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

    // MARK: Écoute

    private var selectedVoice: ScoreVoice? {
        reader.voices.first { $0.id == score?.voiceID }
    }

    private func startListening() {
        reader.isAnnotating = false
        isListening = true
        reader.onMeasureTap = { player.play(from: $0) }
        loadVoice()
    }

    private func stopListening() {
        isListening = false
        reader.onMeasureTap = nil
        player.close()
    }

    private func loadVoice() {
        let voiceID = selectedVoice?.id
        Task {
            do {
                let playback = try await reader.playback(of: voiceID)
                guard isListening, selectedVoice?.id == voiceID else { return }
                player.load(playback, from: reader.firstVisibleMeasure)
            } catch {
                player.error = error.localizedDescription
                stopListening()
            }
        }
    }

    /// Reprend là où la lecture s'est arrêtée, ou en haut de la page affichée si elle a changé.
    private func resume() {
        if let measure = player.measure, reader.measures[measure].page == reader.page {
            player.play()
        } else {
            player.play(from: reader.firstVisibleMeasure)
        }
    }

    // MARK: Annotations

    private var displayedMarks: [DisplayedMark] {
        (score?.marks ?? [])
            .sorted { ($0.measure, $0.id.uuidString) < ($1.measure, $1.id.uuidString) }
            .map { DisplayedMark(id: $0.id, measure: $0.measure, text: $0.text, destination: $0.destination) }
    }

    private func loadDrawings() -> [Int: PKDrawing] {
        let pages = (score?.ink ?? []).compactMap { ink in
            (try? PKDrawing(data: ink.drawing)).map { (ink.page, $0) }
        }
        return Dictionary(pages) { first, _ in first }
    }

    private func save(_ drawing: PKDrawing, onPage page: Int) {
        guard let score else { return }
        let data = drawing.dataRepresentation()
        if let ink = score.ink.first(where: { $0.page == page }) {
            ink.drawing = data
        } else {
            score.ink.append(PageInk(page: page, drawing: data))
        }
        do {
            try modelContext.save()
        } catch {
            inkError = error.localizedDescription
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
        let selected = selectedVoice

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
