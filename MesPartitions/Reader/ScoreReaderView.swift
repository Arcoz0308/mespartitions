import SwiftData
import SwiftUI
import WebKit

/// Voix proposée par le lecteur : une portée, ou un pupitre d'une portée partagée.
struct ScoreVoice: Identifiable, Decodable {
    let id: String
    let name: String
}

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
    @State private var voices: [ScoreVoice] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var isShowingPronunciation = false

    var body: some View {
        Group {
            if let musicXML {
                ScorePageView(
                    title: title,
                    musicXML: musicXML,
                    highlight: VoiceHighlight(voiceID: score?.voiceID, guideStyle: guideStyle)
                ) { result in
                    isLoading = false
                    switch result {
                    case .success(let voices): self.voices = voices
                    case .failure(let error): loadError = error.localizedDescription
                    }
                }
                .opacity(loadError == nil ? 1 : 0)
                .overlay {
                    if let loadError {
                        ContentUnavailableView(
                            "Partition illisible",
                            systemImage: "exclamationmark.triangle",
                            description: Text(loadError)
                        )
                    } else if isLoading {
                        ProgressView("Chargement de la partition")
                    }
                }
            } else {
                ContentUnavailableView("Partition introuvable", systemImage: "music.note")
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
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

    private func voiceMenu(for score: Score) -> some View {
        let selected = voices.first { $0.id == score.voiceID }

        return Menu {
            Picker("Ma voix", selection: Binding(
                get: { selected?.id },
                set: { choice in
                    score.voiceID = choice
                    try? modelContext.save()
                }
            )) {
                Text("Toutes les voix").tag(String?.none)
                ForEach(voices) { voice in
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
        .disabled(voices.isEmpty)
    }
}

private struct VoiceHighlight: Equatable {
    let voiceID: String?
    let guideStyle: GuideStyle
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

private struct ScorePageView: UIViewRepresentable {
    let title: String
    let musicXML: Data
    let highlight: VoiceHighlight
    let onLoad: (Result<[ScoreVoice], Error>) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(title: title, musicXML: musicXML, highlight: highlight, onLoad: onLoad)
    }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = context.coordinator

        if let page = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Renderer") {
            webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        } else {
            Task { @MainActor in
                onLoad(.failure(CocoaError(.fileNoSuchFile)))
            }
        }
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.show(highlight, in: webView)
    }

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        let title: String
        let musicXML: Data
        let onLoad: (Result<[ScoreVoice], Error>) -> Void
        private var highlight: VoiceHighlight
        private var isRendered = false

        init(
            title: String,
            musicXML: Data,
            highlight: VoiceHighlight,
            onLoad: @escaping (Result<[ScoreVoice], Error>) -> Void
        ) {
            self.title = title
            self.musicXML = musicXML
            self.highlight = highlight
            self.onLoad = onLoad
        }

        /// Avant la fin du rendu, le choix est retenu puis appliqué avec la première page.
        func show(_ highlight: VoiceHighlight, in webView: WKWebView) {
            guard highlight != self.highlight else { return }
            self.highlight = highlight
            guard isRendered else { return }
            Task {
                do {
                    try await applyHighlight(in: webView)
                } catch {
                    onLoad(.failure(error))
                }
            }
        }

        private func applyHighlight(in webView: WKWebView) async throws {
            _ = try await webView.callAsyncJavaScript(
                "window.selectVoice(voice, guide);",
                arguments: ["voice": highlight.voiceID ?? NSNull(), "guide": highlight.guideStyle.rawValue],
                in: nil,
                contentWorld: .page
            )
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task {
                do {
                    let voices = try await webView.callAsyncJavaScript(
                        "return JSON.stringify(await window.renderScore(base64, title));",
                        arguments: ["base64": musicXML.base64EncodedString(), "title": title],
                        in: nil,
                        contentWorld: .page
                    )
                    let json = Data((voices as? String ?? "[]").utf8)
                    isRendered = true
                    try await applyHighlight(in: webView)
                    onLoad(.success(try JSONDecoder().decode([ScoreVoice].self, from: json)))
                } catch {
                    onLoad(.failure(error))
                }
            }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            onLoad(.failure(error))
        }

        func webView(
            _ webView: WKWebView,
            didFailProvisionalNavigation navigation: WKNavigation!,
            withError error: Error
        ) {
            onLoad(.failure(error))
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            onLoad(.failure(CocoaError(.fileReadUnknown)))
        }
    }
}
