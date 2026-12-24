import SwiftData
import SwiftUI
import WebKit

struct ScoreReaderView: View {
    let title: String
    let musicXML: Data?
    var score: Score? = nil

    @State private var isLoading = true
    @State private var loadError: String?
    @State private var isShowingPronunciation = false

    var body: some View {
        Group {
            if let musicXML {
                ScorePageView(title: title, musicXML: musicXML) { result in
                    isLoading = false
                    if case .failure(let error) = result {
                        loadError = error.localizedDescription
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
    let onLoad: (Result<Void, Error>) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(title: title, musicXML: musicXML, onLoad: onLoad)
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

    func updateUIView(_ webView: WKWebView, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, WKNavigationDelegate {
        let title: String
        let musicXML: Data
        let onLoad: (Result<Void, Error>) -> Void

        init(title: String, musicXML: Data, onLoad: @escaping (Result<Void, Error>) -> Void) {
            self.title = title
            self.musicXML = musicXML
            self.onLoad = onLoad
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            Task {
                do {
                    _ = try await webView.callAsyncJavaScript(
                        "await window.renderScore(base64, title);",
                        arguments: ["base64": musicXML.base64EncodedString(), "title": title],
                        in: nil,
                        contentWorld: .page
                    )
                    onLoad(.success(()))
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
