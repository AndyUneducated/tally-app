import Foundation
import Testing
@testable import EventLogCore

struct CRC32Tests {
    @Test func knownVectors() {
        #expect(CRC32.checksum(Data()) == 0)
        #expect(CRC32.checksum(Data("a".utf8)) == 0xE8B7_BE43)
        #expect(CRC32.checksum(Data("123456789".utf8)) == 0xCBF4_3926)
        #expect(CRC32.checksum(Data("The quick brown fox jumps over the lazy dog".utf8)) == 0x414F_A339)
    }

    @Test func incrementalMatchesOneShot() {
        var crc = CRC32()
        crc.update(Data("1234".utf8))
        crc.update(Data("56789".utf8))
        #expect(crc.value == 0xCBF4_3926)
    }
}

struct ZipTests {
    private static let files: [ZipFile] = [
        ZipFile(path: "README.md", data: Data("# Hello\r\n".utf8)),
        ZipFile(path: "empty.txt", data: Data()),
        ZipFile(path: "csv/头疼.csv", data: Data("\u{FEFF}date,程度\r\n2026-11-30,轻\r\n".utf8)),
        ZipFile(path: "csv/Café (2).csv", data: Data(repeating: 0x41, count: 10_000)),
        ZipFile(path: "random.bin", data: Data((0..<4096).map { UInt8(truncatingIfNeeded: $0 &* 2_654_435_761 >> 7) })),
    ]

    @Test func roundTripKeepsNamesAndBytes() throws {
        let archive = ZipWriter.archive(Self.files, modified: Date(timeIntervalSince1970: 1_796_000_000))
        let read = try ZipReader.files(in: archive)
        #expect(read.map(\.path) == Self.files.map(\.path))
        #expect(read.map(\.data) == Self.files.map(\.data))
    }

    @Test func repetitiveDataIsCompressed() throws {
        let archive = ZipWriter.archive([ZipFile(path: "a.txt", data: Data(repeating: 0x41, count: 100_000))])
        #expect(archive.count < 2_000)
        #expect(try ZipReader.files(in: archive).first?.data.count == 100_000)
    }

    @Test func emptyArchiveRoundTrips() throws {
        #expect(try ZipReader.files(in: ZipWriter.archive([])).isEmpty)
    }

    @Test func rejectsWhatIsNotAZip() {
        #expect(throws: ZipError.self) { try ZipReader.files(in: Data("not a zip".utf8)) }
        #expect(throws: ZipError.self) { try ZipReader.files(in: Data()) }
    }

    @Test func detectsCorruptedContent() throws {
        var archive = ZipWriter.archive([ZipFile(path: "a.txt", data: Data("hello world, hello world".utf8))])
        // Flip a byte inside the first file's data (just after its 30-byte header and 5-byte name).
        archive[30 + 5 + 2] ^= 0xFF
        #expect(throws: ZipError.self) { try ZipReader.files(in: archive) }
    }

    #if os(macOS)
    /// The archive must open with the system's own unzip, the way the owner's Mac will open it.
    @Test func systemUnzipAcceptsTheArchive() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "ziptest-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "test.zip")
        try ZipWriter.archive(Self.files).write(to: url)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/unzip")
        process.arguments = ["-t", url.path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()
        let output = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        #expect(process.terminationStatus == 0, "\(output)")
        #expect(output.contains("No errors detected"))
    }
    #endif
}
