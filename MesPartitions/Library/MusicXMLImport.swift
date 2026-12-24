import Foundation

enum MusicXMLImport {
    static func read(from url: URL) throws -> Data {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        let data = try Data(contentsOf: url)
        let root = RootElement()
        let parser = XMLParser(data: data)
        parser.externalEntityResolvingPolicy = .never
        parser.delegate = root

        guard parser.parse(), root.name == "score-partwise", root.hasMeasure else {
            throw ImportError.unsupportedScore
        }
        return data
    }

    private final class RootElement: NSObject, XMLParserDelegate {
        var name: String?
        var hasMeasure = false

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName: String?,
            attributes: [String: String]
        ) {
            if name == nil {
                name = elementName
            }
            if elementName == "measure" {
                hasMeasure = true
            }
        }
    }

    private enum ImportError: LocalizedError {
        case unsupportedScore

        var errorDescription: String? {
            "Ce fichier ne contient pas de partition MusicXML lisible. Essaie un export MusicXML non compressé depuis MuseScore Studio."
        }
    }
}
