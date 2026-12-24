import Observation
import PencilKit
import SwiftUI
import WebKit

/// Voix proposée par le lecteur : une portée, ou un pupitre d'une portée partagée.
struct ScoreVoice: Identifiable, Decodable {
    let id: String
    let name: String
}

/// Mesure gravée. Sa position dans `ReaderController.measures` l'identifie, car un numéro peut se répéter.
struct ScoreMeasure: Decodable {
    let number: String
    /// Numéros des silences regroupés avec cette mesure par la gravure.
    var hidden: [String] = []
    let page: Int

    func carries(_ wanted: String) -> Bool {
        number == wanted || hidden.contains(wanted)
    }
}

/// Repère tel qu'il est dessiné sur la partition.
struct DisplayedMark: Equatable {
    let id: UUID
    let measure: Int
    let text: String
    let destination: Int?
}

/// Ce que l'utilisateur vient de toucher et qui demande un éditeur.
enum MarkRequest: Identifiable {
    case add(measure: Int)
    case edit(UUID)

    var id: String {
        switch self {
        case .add(let measure): "add-\(measure)"
        case .edit(let id): id.uuidString
        }
    }
}

/// Réglages d'affichage appliqués à la partition sans relancer la gravure.
struct ReaderDisplay: Equatable {
    var voiceID: String?
    var guideStyle = GuideStyle.gray
    var showsMeasureNumbers = false
    var marks: [DisplayedMark] = []
}

struct ScorePageView: UIViewRepresentable {
    let reader: ReaderController
    let title: String
    let musicXML: Data
    let display: ReaderDisplay
    /// Page affichée à l'ouverture, ramenée à la dernière si elle n'existe plus.
    let startPage: () -> Int
    let loadDrawings: () -> [Int: PKDrawing]
    let onDraw: (Int, PKDrawing) -> Void

    func makeUIView(context: Context) -> WKWebView {
        let webView = reader.open(title: title, musicXML: musicXML, display: display, page: startPage())
        reader.addInk(loadDrawings(), onChange: onDraw)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        reader.show(display)
    }
}

/// Relie l'interface SwiftUI à la page web : chargement, pages et mesures.
@MainActor
@Observable
final class ReaderController: NSObject {
    private(set) var voices: [ScoreVoice] = []
    private(set) var measures: [ScoreMeasure] = []
    private(set) var pageCount = 0
    /// Deux en paysage. `page` désigne alors la page de gauche.
    private(set) var pagesPerScreen = 1
    private(set) var page = 0 {
        didSet { ink?.show(page: page) }
    }
    private(set) var isLoading = true
    private(set) var loadError: String?
    var markRequest: MarkRequest?
    var isAnnotating = false {
        didSet { ink?.setActive(isAnnotating) }
    }

    /// Pendant l'écoute, toucher une mesure y place la lecture.
    @ObservationIgnored var onMeasureTap: ((Int) -> Void)?

    /// Tourner au-delà de la première page (-1) ou de la dernière (1).
    @ObservationIgnored var onTurnPastEnd: ((Int) -> Void)?

    @ObservationIgnored private var webView: WKWebView?
    @ObservationIgnored private var ink: InkLayer?
    @ObservationIgnored private var title = ""
    @ObservationIgnored private var musicXML = Data()
    @ObservationIgnored private var display = ReaderDisplay()
    @ObservationIgnored private var startPage = 0
    @ObservationIgnored private var interruptions = 0
    @ObservationIgnored private var needsReload = false

    var isReady: Bool { !isLoading && loadError == nil && !measures.isEmpty }

    // MARK: Chargement

    func open(title: String, musicXML: Data, display: ReaderDisplay, page: Int) -> WKWebView {
        self.title = title
        self.musicXML = musicXML
        self.display = display
        startPage = page

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.add(LayoutMessages(reader: self), name: "layout")
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.navigationDelegate = self
        webView.scrollView.delegate = self
        webView.scrollView.isPagingEnabled = true
        webView.scrollView.showsHorizontalScrollIndicator = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        addGestures(to: webView)
        self.webView = webView
        loadRenderer()
        return webView
    }

    private func loadRenderer() {
        if let page = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "Renderer") {
            webView?.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        } else {
            Task { fail(CocoaError(.fileNoSuchFile)) }
        }
    }

    /// iPadOS peut arrêter le processus web pour récupérer sa mémoire, surtout en arrière-plan.
    private func recover() {
        interruptions += 1
        guard interruptions <= 3 else { return fail(CocoaError(.fileReadUnknown)) }
        if !isLoading { startPage = page }
        isLoading = true
        loadError = nil
        needsReload = true
        if UIApplication.shared.applicationState != .background { reloadIfNeeded() }
    }

    func reloadIfNeeded() {
        guard needsReload else { return }
        needsReload = false
        loadRenderer()
    }

    func addInk(_ drawings: [Int: PKDrawing], onChange: @escaping (Int, PKDrawing) -> Void) {
        guard let scrollView = webView?.scrollView else { return }
        ink = InkLayer(scrollView: scrollView, drawings: drawings, onChange: onChange)
    }

    /// Avant la fin du rendu, le choix est retenu puis appliqué avec la première page.
    func show(_ display: ReaderDisplay) {
        guard display != self.display else { return }
        self.display = display
        guard !isLoading else { return }
        Task {
            do { try await applyDisplay() } catch { fail(error) }
        }
    }

    private func applyDisplay() async throws {
        try await call(
            "window.selectVoice(voice, guide); window.showMeasureNumbers(numbers); window.showMarks(marks);",
            [
                "voice": display.voiceID ?? NSNull(),
                "guide": display.guideStyle.rawValue,
                "numbers": display.showsMeasureNumbers,
                "marks": display.marks.map { mark in
                    [
                        "id": mark.id.uuidString,
                        "measure": mark.measure,
                        "text": mark.text,
                        "isLink": mark.destination != nil
                    ] as [String: Any]
                }
            ]
        )
    }

    private func render() async throws {
        struct Rendering: Decodable {
            let voices: [ScoreVoice]
            let measures: [ScoreMeasure]
            let layout: PageLayout
        }
        let result = try await call(
            "return JSON.stringify(await window.renderScore(base64, title, page));",
            ["base64": musicXML.base64EncodedString(), "title": title, "page": startPage]
        )
        let rendering = try JSONDecoder().decode(Rendering.self, from: Data((result as? String ?? "").utf8))
        try await applyDisplay()
        voices = rendering.voices
        measures = rendering.measures
        pageCount = rendering.layout.pages.count
        pagesPerScreen = rendering.layout.columns
        page = firstPage(ofScreenShowing: min(startPage, max(0, pageCount - 1)))
        ink?.setLayout(rendering.layout)
        isLoading = false
        loadError = nil
        interruptions = 0
        alignPage(animated: false)
    }

    private func fail(_ error: Error) {
        // `recover` s'en charge : la partition va être rechargée.
        if (error as? WKError)?.code == .webContentProcessTerminated { return }
        isLoading = false
        loadError = error.localizedDescription
    }

    @discardableResult
    private func call(_ script: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
        try await webView?.callAsyncJavaScript(script, arguments: arguments, in: nil, contentWorld: .page)
    }

    // MARK: Pages

    var visiblePages: Range<Int> {
        page..<max(page + 1, min(page + pagesPerScreen, pageCount))
    }

    var isAtEnd: Bool { visiblePages.upperBound >= pageCount }

    /// `step` compte des écrans : une page, ou deux en paysage.
    func turnPage(by step: Int) {
        guard !isLoading else { return }
        let target = page + step * pagesPerScreen
        if (0..<pageCount).contains(target) {
            go(toPage: target)
        } else {
            onTurnPastEnd?(step)
        }
    }

    func go(toPage target: Int) {
        guard (0..<pageCount).contains(target) else { return }
        let first = firstPage(ofScreenShowing: target)
        guard first != page else { return }
        page = first
        alignPage(animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private func firstPage(ofScreenShowing page: Int) -> Int {
        page - page % pagesPerScreen
    }

    private func alignPage(animated: Bool) {
        guard let scrollView = webView?.scrollView else { return }
        let x = CGFloat(page / pagesPerScreen) * scrollView.bounds.width * scrollView.zoomScale
        scrollView.setContentOffset(CGPoint(x: x, y: 0), animated: animated)
    }

    /// Va à une mesure et la souligne. Avec un zoom, la mesure est ramenée au centre.
    func go(toMeasure index: Int) {
        guard measures.indices.contains(index) else { return }
        go(toPage: measures[index].page)
        Task {
            let result = try? await call(
                "return JSON.stringify(window.revealMeasure(index));", ["index": index]
            )
            guard isZoomed, let scrollView = webView?.scrollView,
                  let json = result as? String,
                  let frame = try? JSONDecoder().decode(CGRect.Web.self, from: Data(json.utf8)).rect
            else { return }
            let zoom = scrollView.zoomScale
            let size = scrollView.bounds.size
            let slot = size.width * zoom
            let start = CGFloat(page / pagesPerScreen) * slot
            let x = min(max(frame.midX * zoom - size.width / 2, start), start + slot - size.width)
            let y = min(max(frame.midY * zoom - size.height / 2, 0), scrollView.contentSize.height - size.height)
            scrollView.setContentOffset(CGPoint(x: x, y: y), animated: !UIAccessibility.isReduceMotionEnabled)
        }
    }

    // MARK: Écoute

    func playback(of voiceID: String?) async throws -> VoicePlayback {
        let result = try await call(
            "return JSON.stringify(window.playback(voice));", ["voice": voiceID ?? NSNull()]
        )
        return try JSONDecoder().decode(VoicePlayback.self, from: Data((result as? String ?? "").utf8))
    }

    /// Teinte la mesure jouée et tourne la page quand la musique en change.
    func follow(_ index: Int?, after previous: Int?) {
        Task { _ = try? await call("window.showPlaying(index);", ["index": index ?? NSNull()]) }
        guard let index, measures.indices.contains(index) else { return }
        let target = measures[index].page
        if let previous, measures.indices.contains(previous), measures[previous].page == target { return }
        go(toPage: target)
    }

    var firstVisibleMeasure: Int {
        measures.firstIndex { visiblePages.contains($0.page) } ?? 0
    }

    func isVisible(measure index: Int) -> Bool {
        measures.indices.contains(index) && visiblePages.contains(measures[index].page)
    }

    fileprivate func layoutDidChange(_ layout: PageLayout) {
        guard !isLoading else { return }
        pagesPerScreen = layout.columns
        page = firstPage(ofScreenShowing: page)
        alignPage(animated: false)
        ink?.setLayout(layout)
    }

    private var isZoomed: Bool {
        guard let scrollView = webView?.scrollView else { return false }
        return scrollView.zoomScale > scrollView.minimumZoomScale * 1.01
    }

    private func readPage(from scrollView: UIScrollView) {
        let width = scrollView.bounds.width * scrollView.zoomScale
        guard width > 0, pageCount > 0 else { return }
        let visible = Int((scrollView.contentOffset.x + scrollView.bounds.width / 2) / width)
        page = firstPage(ofScreenShowing: min(max(0, visible * pagesPerScreen), pageCount - 1))
    }

    // MARK: Gestes

    private func addGestures(to webView: WKWebView) {
        // Le doigt navigue, le Pencil écrit.
        let fingers = [UITouch.TouchType.direct, .indirectPointer].map { NSNumber(value: $0.rawValue) }
        let tap = UITapGestureRecognizer(target: self, action: #selector(didTap))
        tap.delegate = self
        tap.allowedTouchTypes = fingers
        webView.addGestureRecognizer(tap)
        let press = UILongPressGestureRecognizer(target: self, action: #selector(didLongPress))
        press.delegate = self
        press.allowedTouchTypes = fingers
        webView.addGestureRecognizer(press)
    }

    private struct TouchedItem: Decodable {
        var mark: UUID?
        var measure: Int?
    }

    /// À lire dès l'action du geste : sa position n'est plus fiable une fois qu'il est terminé.
    private func pagePoint(of gesture: UIGestureRecognizer) -> CGPoint {
        guard let scrollView = webView?.scrollView else { return .zero }
        let point = gesture.location(in: scrollView)
        return CGPoint(x: point.x / scrollView.zoomScale, y: point.y / scrollView.zoomScale)
    }

    private func item(at point: CGPoint) async -> TouchedItem? {
        let result = try? await call(
            "return JSON.stringify(window.itemAt(x, y));", ["x": point.x, "y": point.y]
        )
        return try? JSONDecoder().decode(TouchedItem.self, from: Data((result as? String ?? "").utf8))
    }

    @objc private func didLongPress(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, !isLoading, !isAnnotating else { return }
        let point = pagePoint(of: press)
        Task {
            guard let item = await item(at: point) else { return }
            if let id = item.mark {
                markRequest = .edit(id)
            } else if let measure = item.measure {
                markRequest = .add(measure: measure)
            } else {
                return
            }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        }
    }

    @objc private func didTap(_ tap: UITapGestureRecognizer) {
        // Pendant l'annotation, la paume posée sur l'écran ne doit rien déclencher.
        guard let webView, !isLoading, !isAnnotating else { return }
        let x = tap.location(in: webView).x
        let point = pagePoint(of: tap)
        Task {
            let item = await item(at: point)
            if let id = item?.mark, let mark = display.marks.first(where: { $0.id == id }) {
                if let destination = mark.destination {
                    go(toMeasure: destination)
                } else {
                    markRequest = .edit(id)
                }
            } else if let onMeasureTap, let measure = item?.measure {
                onMeasureTap(measure)
            } else if !isZoomed {
                turnPage(atEdge: x, width: webView.bounds.width)
            }
        }
    }

    /// Toucher le bord droit ou gauche de l'écran tourne la page.
    private func turnPage(atEdge x: CGFloat, width: CGFloat) {
        if x < width * 0.15 {
            turnPage(by: -1)
        } else if x > width * 0.85 {
            turnPage(by: 1)
        }
    }
}

extension ReaderController: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

extension ReaderController: UIScrollViewDelegate {
    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        // Seul le doigt change la page ici : une rotation déplace aussi le contenu.
        if scrollView.isTracking || scrollView.isDecelerating { readPage(from: scrollView) }
        ink?.layout()
    }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        scrollView.isPagingEnabled = !isZoomed
        ink?.layout()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        scrollView.isPagingEnabled = !isZoomed
        readPage(from: scrollView)
        if !isZoomed { alignPage(animated: true) }
    }
}

extension ReaderController: WKNavigationDelegate {
    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task {
            do { try await render() } catch { fail(error) }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        fail(error)
    }

    func webView(
        _ webView: WKWebView,
        didFailProvisionalNavigation navigation: WKNavigation!,
        withError error: Error
    ) {
        fail(error)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        recover()
    }
}

/// `WKUserContentController` retient son destinataire : ce relais évite un cycle avec le lecteur.
private final class LayoutMessages: NSObject, WKScriptMessageHandler {
    weak var reader: ReaderController?

    init(reader: ReaderController) {
        self.reader = reader
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let data = try? JSONSerialization.data(withJSONObject: message.body),
              let layout = try? JSONDecoder().decode(PageLayout.self, from: data) else { return }
        reader?.layoutDidChange(layout)
    }
}

/// Pages placées par `reader.js` : une ou deux par écran, et leur cadre dans la page web sans zoom.
struct PageLayout: Decodable {
    let columns: Int
    let pages: [CGRect.Web]
}

extension CGRect {
    /// Cadre renvoyé par `reader.js`, en points de la page web sans zoom.
    struct Web: Decodable {
        let x, y, width, height: CGFloat
        var rect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    }
}
