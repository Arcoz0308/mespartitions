import Foundation
import UniformTypeIdentifiers

extension UTType {
    static let musicXML = UTType(importedAs: "com.recordare.musicxml.uncompressed", conformingTo: .xml)
    static let compressedMusicXML = UTType(importedAs: "com.recordare.musicxml", conformingTo: .data)
}

enum MusicXMLImport {
    static let types: [UTType] = [.musicXML, .compressedMusicXML, .xml]

    /// Lit une partition hors du fil principal : un long morceau prend un moment à analyser.
    @concurrent
    static func read(from url: URL) async throws -> Data {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer {
            if hasAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }
        return try score(in: Data(contentsOf: url))
    }

    /// Renvoie le document MusicXML, extrait de son archive si c'est un `.mxl`.
    static func score(in data: Data) throws -> Data {
        let document = data.starts(with: Array("PK".utf8)) ? try extract(from: data) : data
        let scan = try XMLScan(of: document)
        guard scan.root == "score-partwise", scan.hasMeasure else { throw ImportError.unsupportedScore }
        return document
    }

    private static func extract(from data: Data) throws -> Data {
        do {
            let archive = try ZipArchive(data: data)
            // Le premier fichier annoncé est la partition ; les suivants en sont d'autres formats.
            let container = try XMLScan(of: archive.contents(of: "META-INF/container.xml"))
            guard let path = container.firstRootFile else { throw ImportError.unsupportedScore }
            return try archive.contents(of: path)
        } catch {
            throw ImportError.unsupportedScore
        }
    }

    private final class XMLScan: NSObject, XMLParserDelegate {
        private(set) var root: String?
        private(set) var hasMeasure = false
        private(set) var firstRootFile: String?

        init(of data: Data) throws {
            super.init()
            let parser = XMLParser(data: data)
            parser.externalEntityResolvingPolicy = .never
            parser.delegate = self
            guard parser.parse() else { throw ImportError.unsupportedScore }
        }

        func parser(
            _ parser: XMLParser,
            didStartElement elementName: String,
            namespaceURI: String?,
            qualifiedName: String?,
            attributes: [String: String]
        ) {
            if root == nil { root = elementName }
            if elementName == "measure" { hasMeasure = true }
            if elementName == "rootfile", firstRootFile == nil { firstRootFile = attributes["full-path"] }
        }
    }

    private enum ImportError: LocalizedError {
        case unsupportedScore

        var errorDescription: String? {
            "Ce fichier ne contient pas de partition MusicXML lisible. Essaie un nouvel export MusicXML depuis MuseScore Studio."
        }
    }
}
