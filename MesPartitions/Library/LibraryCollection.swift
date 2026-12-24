import ImageIO
import SwiftData
import SwiftUI

enum LibrarySort: String {
    case manual, alphabetical
}

enum LibraryLayout: String {
    case tiles, compact
}

/// Écran de la bibliothèque : l'accueil ou le contenu d'un dossier.
enum LibraryFolder: Hashable, Identifiable {
    case home
    case samples
    case ungrouped
    case group(PersistentIdentifier)

    var id: Self { self }
}

/// Dossier ou partition, tel qu'il apparaît dans la bibliothèque.
struct LibraryItem: Identifiable {
    let id: AnyHashable
    let title: String
    var details: String?
    var cover: Data?
    var symbol = "music.note"
    let tint: Color
    /// Commandes du bouton « … » et de l'appui long.
    var menu: AnyView?
    let open: () -> Void
}

/// Affiche les mêmes éléments en tuiles ou en liste compacte.
struct LibraryCollection: View {
    let items: [LibraryItem]
    let layout: LibraryLayout
    /// `nil` quand l'ordre affiché n'est pas celui de l'utilisateur.
    let onReorder: (([LibraryItem]) -> Void)?

    private static let columns = [
        GridItem(.flexible(minimum: 0), spacing: 16),
        GridItem(.flexible(minimum: 0))
    ]

    var body: some View {
        switch layout {
        case .tiles:
            ScrollView {
                LazyVGrid(columns: Self.columns, spacing: 16) {
                    ForEach(items) { item in
                        Button(action: item.open) {
                            LibraryTile(item: item)
                        }
                        .buttonStyle(.plain)
                        .contextMenu { item.menu }
                        .overlay(alignment: .topTrailing) {
                            LibraryItemMenu(item: item)
                                .buttonStyle(.glass)
                                .buttonBorderShape(.circle)
                                .padding(10)
                        }
                    }
                }
                .padding(24)
            }
            .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        case .compact:
            List {
                ForEach(items) { item in
                    HStack(spacing: 12) {
                        Button(action: item.open) {
                            LibraryRow(item: item)
                        }
                        .buttonStyle(.plain)
                        LibraryItemMenu(item: item)
                            .buttonStyle(.borderless)
                    }
                    .contextMenu { item.menu }
                }
                .onMove(perform: onReorder.map { reorder in
                    { source, destination in
                        var reordered = items
                        reordered.move(fromOffsets: source, toOffset: destination)
                        reorder(reordered)
                    }
                })
            }
        }
    }
}

/// Range les éléments à la main, avec une poignée par ligne.
struct ReorderView: View {
    @Environment(\.dismiss) private var dismiss
    @State var items: [LibraryItem]
    let onSave: ([LibraryItem]) -> Void

    var body: some View {
        NavigationStack {
            List {
                ForEach(items) { LibraryRow(item: $0) }
                    .onMove { items.move(fromOffsets: $0, toOffset: $1) }
            }
            .environment(\.editMode, .constant(.active))
            .navigationTitle("Réorganiser")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Annuler") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Enregistrer") {
                        onSave(items)
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct LibraryItemMenu: View {
    let item: LibraryItem

    var body: some View {
        if let menu = item.menu {
            Menu {
                menu
            } label: {
                Image(systemName: "ellipsis")
                    .frame(width: 28, height: 28)
                    .contentShape(.rect)
            }
            .accessibilityLabel("Options de \(item.title)")
        }
    }
}

private struct LibraryRow: View {
    let item: LibraryItem

    var body: some View {
        HStack(spacing: 12) {
            LibraryArtwork(item: item, width: 44, height: 44)
                .clipShape(.rect(cornerRadius: 8))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                if let details = item.details {
                    Text(details)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

private struct LibraryTile: View {
    let item: LibraryItem

    var body: some View {
        RoundedRectangle(cornerRadius: 20)
            .fill(.background)
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                GeometryReader { geometry in
                    VStack(alignment: .leading, spacing: 0) {
                        LibraryArtwork(item: item, width: geometry.size.width, height: geometry.size.height * 0.63)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.title)
                                .font(.title3.weight(.semibold))
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                                .layoutPriority(1)
                            if let details = item.details {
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
            .accessibilityLabel(item.title)
            .accessibilityHint(item.details ?? "")
    }
}

private struct LibraryArtwork: View {
    let item: LibraryItem
    let width: CGFloat
    let height: CGFloat

    @Environment(\.displayScale) private var displayScale
    @State private var loaded: UIImage?

    var body: some View {
        Group {
            if let cover = item.cover, let image = CoverCache.image(for: cover, isSmall: isSmall) ?? loaded {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
            } else {
                Rectangle()
                    .fill(item.tint.opacity(0.14))
                    .frame(width: width, height: height)
                    .overlay {
                        Image(systemName: item.symbol)
                            .font(.system(size: min(68, height * (height < 60 ? 0.45 : 0.34)), weight: .medium))
                            .foregroundStyle(item.tint)
                    }
            }
        }
        .accessibilityHidden(true)
        .task(id: item.cover) {
            guard let cover = item.cover else { return loaded = nil }
            loaded = await CoverCache.load(cover, isSmall: isSmall, scale: displayScale)
        }
    }

    private var isSmall: Bool { height < 60 }
}

/// Couvertures réduites à leur taille d'affichage, décodées hors du fil principal et gardées en mémoire.
@MainActor
private enum CoverCache {
    private static let tiles = NSCache<NSData, UIImage>()
    private static let rows = NSCache<NSData, UIImage>()

    static func image(for cover: Data, isSmall: Bool) -> UIImage? {
        (isSmall ? rows : tiles).object(forKey: cover as NSData)
    }

    static func load(_ cover: Data, isSmall: Bool, scale: CGFloat) async -> UIImage? {
        if let image = image(for: cover, isSmall: isSmall) { return image }
        guard let image = await decode(cover, pixels: (isSmall ? 80 : 500) * scale) else { return nil }
        (isSmall ? rows : tiles).setObject(image, forKey: cover as NSData)
        return image
    }

    @concurrent
    private static func decode(_ cover: Data, pixels: CGFloat) async -> UIImage? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels
        ]
        guard let source = CGImageSourceCreateWithData(cover as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return UIImage(cgImage: image)
    }
}
