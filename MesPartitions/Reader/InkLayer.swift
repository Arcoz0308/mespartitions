import PencilKit
import UIKit

/// Encre posée sur les pages : une toile PencilKit transparente par page, au-dessus de la page web.
///
/// Les traits sont exprimés pour une page large de `pageWidth` points. Ils gardent donc leur place
/// sur la musique quels que soient le zoom et l'orientation.
@MainActor
final class InkLayer: NSObject, PKCanvasViewDelegate {
    private static let pageWidth: CGFloat = 1000

    private let scrollView: UIScrollView
    private let onChange: (Int, PKDrawing) -> Void
    private let toolPicker = PKToolPicker()
    private var drawings: [Int: PKDrawing]
    private var canvases: [Int: PKCanvasView] = [:]
    private var pageFrames: [CGRect] = []
    private var pagesPerScreen = 1
    private var currentPage = 0
    private var isActive = false

    init(scrollView: UIScrollView, drawings: [Int: PKDrawing], onChange: @escaping (Int, PKDrawing) -> Void) {
        self.scrollView = scrollView
        self.drawings = drawings
        self.onChange = onChange
        super.init()
        toolPicker.stateAutosaveName = "annotations"
        toolPicker.showsDrawingPolicyControls = false
        toolPicker.colorUserInterfaceStyle = .light
    }

    func setLayout(_ layout: PageLayout) {
        pageFrames = layout.pages.map(\.rect)
        pagesPerScreen = layout.columns
        updateCanvases()
        updateToolPicker()
    }

    func show(page: Int) {
        guard page != currentPage else { return }
        currentPage = page
        updateCanvases()
        updateToolPicker()
    }

    /// Affiche ou masque la palette. Le Pencil écrit dans les deux cas.
    func setActive(_ isActive: Bool) {
        self.isActive = isActive
        #if targetEnvironment(simulator)
        // Le simulateur n'a pas de Pencil : la souris dessine pendant l'annotation.
        canvases.values.forEach { $0.drawingPolicy = isActive ? .anyInput : .pencilOnly }
        #endif
        updateToolPicker()
    }

    private var visiblePages: Range<Int> { currentPage..<currentPage + pagesPerScreen }

    /// Garde une toile pour les pages affichées et leurs voisines seulement.
    private func updateCanvases() {
        let nearby = visiblePages.lowerBound - pagesPerScreen..<visiblePages.upperBound + pagesPerScreen
        let needed = pageFrames.indices.filter(nearby.contains)
        for (page, canvas) in canvases where !needed.contains(page) {
            toolPicker.removeObserver(canvas)
            canvas.removeFromSuperview()
            canvases[page] = nil
        }
        for page in needed where canvases[page] == nil {
            canvases[page] = makeCanvas(for: page)
        }
        layout()
    }

    private func makeCanvas(for page: Int) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.tag = page
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.overrideUserInterfaceStyle = .light // sinon PencilKit inverse les couleurs en mode sombre
        canvas.isScrollEnabled = false
        canvas.contentInsetAdjustmentBehavior = .never
        canvas.drawingPolicy = .pencilOnly
        #if targetEnvironment(simulator)
        if isActive { canvas.drawingPolicy = .anyInput }
        #endif
        canvas.drawing = drawings[page] ?? PKDrawing()
        canvas.delegate = self
        toolPicker.addObserver(canvas)
        canvas.tool = toolPicker.selectedToolItem.tool ?? PKInkingTool(.pen)
        scrollView.addSubview(canvas)
        return canvas
    }

    /// Suit le défilement et le zoom de la page web.
    func layout() {
        let zoom = scrollView.zoomScale
        let isZoomed = zoom > scrollView.minimumZoomScale * 1.01
        for (page, canvas) in canvases where pageFrames.indices.contains(page) {
            let frame = pageFrames[page].applying(CGAffineTransform(scaleX: zoom, y: zoom))
            // Avec un zoom, la toile se limite à la partie visible pour ne pas occuper trop de mémoire.
            let visible = isZoomed ? frame.intersection(scrollView.bounds) : frame
            canvas.isHidden = visible.isEmpty
            guard !visible.isEmpty else { continue }

            let scale = frame.width / Self.pageWidth
            if canvas.zoomScale != scale {
                canvas.minimumZoomScale = min(scale, canvas.minimumZoomScale)
                canvas.maximumZoomScale = max(scale, canvas.maximumZoomScale)
                canvas.zoomScale = scale
                canvas.minimumZoomScale = scale
                canvas.maximumZoomScale = scale
            }
            if canvas.frame != visible { canvas.frame = visible }
            if canvas.contentSize != frame.size { canvas.contentSize = frame.size }
            let offset = CGPoint(x: visible.minX - frame.minX, y: visible.minY - frame.minY)
            if canvas.contentOffset != offset { canvas.contentOffset = offset }
        }
    }

    private func updateToolPicker() {
        for (page, canvas) in canvases {
            toolPicker.setVisible(isActive && visiblePages.contains(page), forFirstResponder: canvas)
        }
        guard let canvas = canvases[currentPage] else { return }
        if isActive {
            canvas.becomeFirstResponder()
        } else {
            canvas.resignFirstResponder()
        }
    }

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        let page = canvasView.tag
        guard canvasView.drawing != drawings[page] ?? PKDrawing() else { return }
        drawings[page] = canvasView.drawing
        onChange(page, canvasView.drawing)
    }
}
