import Compression
import Foundation

/// One file inside a ZIP archive. `path` uses `/` between folders.
public struct ZipFile: Equatable, Sendable {
    public var path: String
    public var data: Data

    public init(path: String, data: Data) {
        self.path = path
        self.data = data
    }
}

/// A minimal ZIP writer (PKWARE APPNOTE 6.3): each file is deflated with Apple's Compression
/// framework when that makes it smaller, stored otherwise. Names are UTF-8 (general purpose flag
/// bit 11), so non-ASCII project names survive. No ZIP64: an export is far below 4 GB.
public enum ZipWriter {
    public static func archive(_ files: [ZipFile], modified: Date = .now, calendar: Calendar = .current) -> Data {
        let (time, date) = dosTimestamp(modified, calendar: calendar)
        var output = Data()
        var central = Data()
        for file in files {
            let name = Data(file.path.utf8)
            let crc = CRC32.checksum(file.data)
            let deflated = deflate(file.data)
            let method: UInt16 = deflated == nil ? 0 : 8
            let body = deflated ?? file.data
            let offset = UInt32(output.count)

            var local = Data()
            local.append(le32: 0x0403_4B50)
            local.append(le16: 20)          // version needed: 2.0 (deflate)
            local.append(le16: 0x0800)      // UTF-8 names
            local.append(le16: method)
            local.append(le16: time)
            local.append(le16: date)
            local.append(le32: crc)
            local.append(le32: UInt32(body.count))
            local.append(le32: UInt32(file.data.count))
            local.append(le16: UInt16(name.count))
            local.append(le16: 0)           // extra field length
            output.append(local)
            output.append(name)
            output.append(body)

            central.append(le32: 0x0201_4B50)
            central.append(le16: 0x0314)    // made by: Unix, spec 2.0
            central.append(le16: 20)
            central.append(le16: 0x0800)
            central.append(le16: method)
            central.append(le16: time)
            central.append(le16: date)
            central.append(le32: crc)
            central.append(le32: UInt32(body.count))
            central.append(le32: UInt32(file.data.count))
            central.append(le16: UInt16(name.count))
            central.append(le16: 0)         // extra
            central.append(le16: 0)         // comment
            central.append(le16: 0)         // disk number
            central.append(le16: 0)         // internal attributes
            central.append(le32: UInt32(0o100644) << 16)   // regular file, rw-r--r--
            central.append(le32: offset)
            central.append(name)
        }
        let centralOffset = UInt32(output.count)
        output.append(central)
        output.append(le32: 0x0605_4B50)
        output.append(le16: 0)
        output.append(le16: 0)
        output.append(le16: UInt16(files.count))
        output.append(le16: UInt16(files.count))
        output.append(le32: UInt32(central.count))
        output.append(le32: centralOffset)
        output.append(le16: 0)              // comment length
        return output
    }

    /// Raw DEFLATE (`COMPRESSION_ZLIB` writes no zlib header), or nil when it would not be smaller.
    static func deflate(_ data: Data) -> Data? {
        guard data.count > 16 else { return nil }
        var destination = Data(count: data.count)
        let written = destination.withUnsafeMutableBytes { (out: UnsafeMutableRawBufferPointer) -> Int in
            data.withUnsafeBytes { (input: UnsafeRawBufferPointer) -> Int in
                compression_encode_buffer(
                    out.bindMemory(to: UInt8.self).baseAddress!, out.count,
                    input.bindMemory(to: UInt8.self).baseAddress!, input.count,
                    nil, COMPRESSION_ZLIB)
            }
        }
        guard written > 0, written < data.count else { return nil }
        return destination.prefix(written)
    }

    /// MS-DOS time and date fields, in the local time of `calendar` (what unzip shows).
    static func dosTimestamp(_ date: Date, calendar: Calendar) -> (time: UInt16, date: UInt16) {
        let c = calendar.gregorian.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = min(max((c.year ?? 1980) - 1980, 0), 127)
        let time = UInt16((c.hour ?? 0) << 11 | (c.minute ?? 0) << 5 | (c.second ?? 0) / 2)
        let day = UInt16(year << 9 | (c.month ?? 1) << 5 | (c.day ?? 1))
        return (time, day)
    }
}

extension Data {
    mutating func append(le16 value: UInt16) {
        append(UInt8(value & 0xFF))
        append(UInt8(value >> 8))
    }

    mutating func append(le32 value: UInt32) {
        for shift in stride(from: 0, to: 32, by: 8) { append(UInt8((value >> UInt32(shift)) & 0xFF)) }
    }
}
