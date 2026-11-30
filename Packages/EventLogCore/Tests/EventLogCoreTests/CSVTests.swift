import Foundation
import Testing
@testable import EventLogCore

struct CSVTests {
    @Test func escapesOnlyWhatNeedsIt() {
        #expect(CSV.escape("plain") == "plain")
        #expect(CSV.escape("") == "")
        #expect(CSV.escape("a,b") == "\"a,b\"")
        #expect(CSV.escape("say \"hi\"") == "\"say \"\"hi\"\"\"")
        #expect(CSV.escape("line1\nline2") == "\"line1\nline2\"")
        #expect(CSV.escape("cr\rhere") == "\"cr\rhere\"")
        #expect(CSV.escape(" padded ") == "\" padded \"")
        #expect(CSV.escape("trailing ") == "\"trailing \"")
        #expect(CSV.escape("头疼；轻") == "头疼；轻")
        #expect(CSV.escape("熬夜; 压力") == "熬夜; 压力")
    }

    @Test func documentHasBOMHeaderAndCRLF() {
        let data = CSV.document([["date", "程度"], ["2026-11-30", "轻"]])
        #expect(Array(data.prefix(3)) == [0xEF, 0xBB, 0xBF])
        let text = String(decoding: data.dropFirst(3), as: UTF8.self)
        #expect(text == "date,程度\r\n2026-11-30,轻\r\n")
    }

    @Test func parsesWhatItWritesBack() throws {
        let rows = [
            ["date", "note", "tags"],
            ["2026-11-30", "a,b \"quoted\"\r\nsecond line", "熬夜; 压力"],
            ["2026-12-01", " padded ", ""],
            ["2026-12-02", "头疼", "x"],
        ]
        let records = try CSV.parse(CSV.document(rows))
        #expect(records.map(\.fields) == rows)
        // Line numbers are where each record starts: the quoted field spans lines 2 and 3.
        #expect(records.map(\.line) == [1, 2, 4, 5])
    }

    @Test func parsesLFOnlyWithoutBOMOrFinalNewline() throws {
        let records = try CSV.parse(Data("a,b\n1,2\n\n3,\"4\"".utf8))
        #expect(records.map(\.fields) == [["a", "b"], ["1", "2"], ["3", "4"]])
        #expect(records.map(\.line) == [1, 2, 4])
    }

    @Test func readsGB18030WhenNotUTF8() throws {
        let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        let data = try #require("日期,程度\r\n2026-11-30,轻\r\n".data(using: encoding))
        #expect(try CSV.parse(data).map(\.fields) == [["日期", "程度"], ["2026-11-30", "轻"]])
    }
}
