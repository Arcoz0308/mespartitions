import Compression
import Foundation

/// Lecture d'une archive ZIP en mémoire, limitée à ce qu'emploie un `.mxl` :
/// fichiers stockés ou compressés par Deflate, sans chiffrement ni ZIP64.
struct ZipArchive {
    private struct Entry {
        let method: Int
        let compressedSize: Int
        let size: Int
        let headerOffset: Int
    }

    /// Une partition est bien plus petite : au-delà, l'archive est fautive ou hostile.
    private static let maximumSize = 200_000_000

    private let bytes: [UInt8]
    private var entries: [String: Entry] = [:]

    init(data: Data) throws {
        bytes = [UInt8](data)
        let end = try endOfDirectory()
        var offset = try integer(at: end + 16, length: 4)
        for _ in 0..<(try integer(at: end + 10, length: 2)) {
            guard try integer(at: offset, length: 4) == 0x0201_4B50 else { throw CocoaError(.fileReadCorruptFile) }
            let isEncrypted = try integer(at: offset + 8, length: 2) & 1 == 1
            let nameLength = try integer(at: offset + 28, length: 2)
            let name = String(decoding: try slice(from: offset + 46, count: nameLength), as: UTF8.self)
            if !isEncrypted {
                entries[name] = Entry(
                    method: try integer(at: offset + 10, length: 2),
                    compressedSize: try integer(at: offset + 20, length: 4),
                    size: try integer(at: offset + 24, length: 4),
                    headerOffset: try integer(at: offset + 42, length: 4)
                )
            }
            offset += 46 + nameLength
                + (try integer(at: offset + 30, length: 2))
                + (try integer(at: offset + 32, length: 2))
        }
    }

    func contents(of name: String) throws -> Data {
        guard let entry = entries[name] else { throw CocoaError(.fileNoSuchFile) }
        let header = entry.headerOffset
        guard try integer(at: header, length: 4) == 0x0403_4B50, entry.size <= Self.maximumSize else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let start = header + 30
            + (try integer(at: header + 26, length: 2))
            + (try integer(at: header + 28, length: 2))
        let packed = try slice(from: start, count: entry.compressedSize)

        switch entry.method {
        case 0:
            return Data(packed)
        case 8:
            // Un octet de plus : un contenu plus long qu'annoncé se remarque.
            var output = [UInt8](repeating: 0, count: entry.size + 1)
            let written = packed.withUnsafeBufferPointer { source -> Int in
                guard let base = source.baseAddress else { return 0 }
                return compression_decode_buffer(&output, output.count, base, source.count, nil, COMPRESSION_ZLIB)
            }
            guard written == entry.size else { throw CocoaError(.fileReadCorruptFile) }
            return Data(output.prefix(written))
        default:
            throw CocoaError(.fileReadCorruptFile)
        }
    }

    /// Le répertoire se termine par un enregistrement de 22 octets, suivi d'un commentaire facultatif.
    private func endOfDirectory() throws -> Int {
        let last = bytes.count - 22
        guard last >= 0 else { throw CocoaError(.fileReadCorruptFile) }
        for offset in stride(from: last, through: max(0, last - 0xFFFF), by: -1)
        where try integer(at: offset, length: 4) == 0x0605_4B50 {
            return offset
        }
        throw CocoaError(.fileReadCorruptFile)
    }

    private func slice(from start: Int, count: Int) throws -> ArraySlice<UInt8> {
        guard start >= 0, count >= 0, start <= bytes.count - count else { throw CocoaError(.fileReadCorruptFile) }
        return bytes[start..<start + count]
    }

    /// Entier petit-boutiste.
    private func integer(at offset: Int, length: Int) throws -> Int {
        try slice(from: offset, count: length).reversed().reduce(0) { $0 << 8 | Int($1) }
    }
}
