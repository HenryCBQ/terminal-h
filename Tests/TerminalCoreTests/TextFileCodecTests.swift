import Foundation
import Testing

@testable import TerminalCore

struct TextFileCodecTests {
    @Test func utf8RoundTripsUnchanged() {
        let data = Data("año = \"señal\"\nok\n".utf8)
        let decoded = TextFileCodec.decode(data)
        #expect(decoded.text == "año = \"señal\"\nok\n")
        #expect(decoded.encoding == .utf8(byteOrderMark: false))
        #expect(decoded.lineEnding == .lf)
        #expect(
            TextFileCodec.encode(decoded.text, encoding: decoded.encoding, lineEnding: decoded.lineEnding) == data)
    }

    @Test func byteOrderMarkIsHiddenAndRestored() {
        let data = Data([0xEF, 0xBB, 0xBF]) + Data("a,b\n".utf8)
        let decoded = TextFileCodec.decode(data)
        #expect(decoded.text == "a,b\n")
        #expect(decoded.encoding == .utf8(byteOrderMark: true))
        #expect(
            TextFileCodec.encode(decoded.text, encoding: decoded.encoding, lineEnding: decoded.lineEnding) == data)
    }

    @Test func crlfIsNormalizedForEditingAndRestoredOnSave() {
        let data = Data("uno\r\ndos\r\ntres\r\n".utf8)
        let decoded = TextFileCodec.decode(data)
        #expect(decoded.text == "uno\ndos\ntres\n")
        #expect(decoded.lineEnding == .crlf)
        let edited = decoded.text + "cuatro\n"
        let saved = TextFileCodec.encode(edited, encoding: decoded.encoding, lineEnding: decoded.lineEnding)
        #expect(saved == Data("uno\r\ndos\r\ntres\r\ncuatro\r\n".utf8))
    }

    @Test func classicMacLineEndingsAreKept() {
        let data = Data("a\rb\r".utf8)
        let decoded = TextFileCodec.decode(data)
        #expect(decoded.lineEnding == .cr)
        #expect(decoded.text == "a\nb\n")
        #expect(
            TextFileCodec.encode(decoded.text, encoding: decoded.encoding, lineEnding: decoded.lineEnding) == data)
    }

    @Test func mostlyLineFeedFilesAreLeftAlone() {
        let data = Data("a\nb\nc\r\n".utf8)
        let decoded = TextFileCodec.decode(data)
        #expect(decoded.lineEnding == .lf)
        #expect(
            TextFileCodec.encode(decoded.text, encoding: decoded.encoding, lineEnding: decoded.lineEnding) == data)
    }

    @Test func invalidUTF8FallsBackToWindows1252AndRoundTrips() {
        let data = Data([0x80, 0x20, 0x63, 0x61, 0x66, 0xE9, 0x93, 0x6F, 0x6B, 0x94, 0x0A])
        let decoded = TextFileCodec.decode(data)
        #expect(decoded.encoding == .windows1252)
        #expect(decoded.text == "€ café“ok”\n")
        #expect(TextFileCodec.encode(decoded.text, encoding: .windows1252, lineEnding: .lf) == data)
        #expect(TextEncoding.windows1252.displayName == "Windows-1252")
    }

    @Test func csvAndTextShareTheSameFallback() {
        let data = Data([0x61, 0x3B, 0x80, 0x0A])
        #expect(CSVParser.decodeText(data) == TextFileCodec.decodeText(data).text)
        #expect(CSVParser.parse(data: data).rows == [["a", "€"]])
    }

    @Test func textThatNoLongerFitsItsEncodingIsNotSilentlyConverted() {
        #expect(TextFileCodec.encode("€ y 😀", encoding: .windows1252, lineEnding: .lf) == nil)
        #expect(TextFileCodec.encode("€", encoding: .latin1, lineEnding: .lf) == nil)
        #expect(TextFileCodec.encode("café", encoding: .latin1, lineEnding: .lf) == Data([0x63, 0x61, 0x66, 0xE9]))
    }

    @Test func crDominantFilesWithSomeCRLFDoNotGainBlankLines() {
        let data = Data("a\rb\r\nc\rd\r".utf8)
        let decoded = TextFileCodec.decode(data)
        #expect(decoded.lineEnding == .cr)
        #expect(decoded.text == "a\nb\nc\nd\n")
    }

    @Test func utf16WithByteOrderMarkRoundTrips() {
        let data = Data([0xFF, 0xFE]) + ("hola\r\n".data(using: .utf16LittleEndian) ?? Data())
        let decoded = TextFileCodec.decode(data)
        #expect(decoded.encoding == .utf16LittleEndian)
        #expect(decoded.text == "hola\n")
        #expect(
            TextFileCodec.encode(decoded.text, encoding: decoded.encoding, lineEnding: decoded.lineEnding) == data)
    }

    @Test func pastedWindowsLineEndingsAreNotDoubled() {
        let data = TextFileCodec.encode("a\r\nb\nc", encoding: .utf8(byteOrderMark: false), lineEnding: .crlf)
        #expect(data == Data("a\r\nb\r\nc".utf8))
    }
}
