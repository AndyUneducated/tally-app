import Compression
import Foundation

public enum ZipError: Error, Equatable {
    /// No end-of-central-directory record: not a ZIP file, or cut short.
    case notAZip
    /// A header points outside the file or has the wrong signature.
    case damaged
    /// Encrypted, ZIP64, or compressed other than stored/deflate.
    case unsupported
    /// A file's content does not match its CRC-32.
    case checksumMismatch(path: String)
    /// An entry, or all the entries read together, would unpack to more than the limit.
    case tooLarge
}

/// A minimal ZIP reader for what `ZipWriter` writes and what macOS and common tools produce:
/// stored or deflated files, UTF-8 or ASCII names, sizes taken from the central directory (so
/// archives written with data descriptors also read). Folder entries are skipped.
public enum ZipReader {
    /// At most this many bytes are unpacked from one archive (each entry and all together).
    public static let defaultLimit = 256 * 1024 * 1024

    /// - Parameters:
    ///   - limit: the most the read entries may unpack to, checked against their declared sizes
    ///     before anything is allocated; inflating never writes past an entry's declared size.
    ///   - including: which entries to read; the others are neither inflated nor checked.
    public static func files(
        in archive: Data, limit: Int = defaultLimit, including: (String) -> Bool = { _ in true }
    ) throws -> [ZipFile] {
        let bytes = [UInt8](archive)
        guard let end = endRecordOffset(bytes) else { throw ZipError.notAZip }
        let count = Int(bytes.le16(at: end + 10))
        let centralSize = Int(bytes.le32(at: end + 12))
        var cursor = Int(bytes.le32(at: end + 16))
        guard cursor + centralSize <= end else { throw ZipError.damaged }

        var files: [ZipFile] = []
        var total = 0
        for _ in 0..<count {
            guard cursor + 46 <= bytes.count, bytes.le32(at: cursor) == 0x0201_4B50 else { throw ZipError.damaged }
            let flags = bytes.le16(at: cursor + 8)
            let method = bytes.le16(at: cursor + 10)
            let crc = bytes.le32(at: cursor + 16)
            let compressedSize = bytes.le32(at: cursor + 20)
            let size = bytes.le32(at: cursor + 24)
            let nameLength = Int(bytes.le16(at: cursor + 28))
            let extraLength = Int(bytes.le16(at: cursor + 30))
            let commentLength = Int(bytes.le16(at: cursor + 32))
            let localOffset = Int(bytes.le32(at: cursor + 42))
            guard cursor + 46 + nameLength <= bytes.count else { throw ZipError.damaged }
            let nameBytes = Array(bytes[(cursor + 46)..<(cursor + 46 + nameLength)])
            cursor += 46 + nameLength + extraLength + commentLength

            guard flags & 1 == 0, compressedSize != 0xFFFF_FFFF, size != 0xFFFF_FFFF,
                  method == 0 || method == 8 else { throw ZipError.unsupported }
            let path = String(validating: nameBytes, as: UTF8.self)
                ?? String(decoding: nameBytes.map { $0 < 0x80 ? $0 : UInt8(ascii: "_") }, as: UTF8.self)
            if path.hasSuffix("/") || !including(path) { continue }
            // Declared sizes are checked before anything is allocated; inflating below never
            // writes past the declared size, so a lying header cannot get past the limit either.
            total += Int(size)
            guard Int(size) <= limit, total <= limit else { throw ZipError.tooLarge }

            guard localOffset + 30 <= bytes.count, bytes.le32(at: localOffset) == 0x0403_4B50 else { throw ZipError.damaged }
            let start = localOffset + 30 + Int(bytes.le16(at: localOffset + 26)) + Int(bytes.le16(at: localOffset + 28))
            guard start + Int(compressedSize) <= bytes.count else { throw ZipError.damaged }
            let body = Data(bytes[start..<(start + Int(compressedSize))])
            let data = method == 0 ? body : try inflate(body, size: Int(size))
            guard data.count == Int(size), CRC32.checksum(data) == crc else { throw ZipError.checksumMismatch(path: path) }
            files.append(ZipFile(path: path, data: data))
        }
        return files
    }

    private static func inflate(_ data: Data, size: Int) throws -> Data {
        guard size > 0 else { return Data() }
        guard !data.isEmpty else { throw ZipError.damaged }
        var destination = Data(count: size + 1)
        let written = destination.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) -> Int in
            data.withUnsafeBytes { (input: UnsafeRawBufferPointer) -> Int in
                compression_decode_buffer(
                    out.bindMemory(to: UInt8.self).baseAddress!, out.count,
                    input.bindMemory(to: UInt8.self).baseAddress!, input.count,
                    nil, COMPRESSION_ZLIB)
            }
        }
        return destination.prefix(written)
    }

    /// The end-of-central-directory record, searched backwards past any archive comment.
    private static func endRecordOffset(_ bytes: [UInt8]) -> Int? {
        guard bytes.count >= 22 else { return nil }
        let lowest = max(0, bytes.count - 22 - 0xFFFF)
        var offset = bytes.count - 22
        while offset >= lowest {
            if bytes.le32(at: offset) == 0x0605_4B50 { return offset }
            offset -= 1
        }
        return nil
    }
}

private extension Array where Element == UInt8 {
    func le16(at offset: Int) -> UInt16 {
        guard offset + 2 <= count else { return 0 }
        return UInt16(self[offset]) | UInt16(self[offset + 1]) << 8
    }

    func le32(at offset: Int) -> UInt32 {
        guard offset + 4 <= count else { return 0 }
        return UInt32(self[offset]) | UInt32(self[offset + 1]) << 8 | UInt32(self[offset + 2]) << 16 | UInt32(self[offset + 3]) << 24
    }
}
