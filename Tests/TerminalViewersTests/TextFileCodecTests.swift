import Foundation
import Testing

@testable import TerminalViewers

struct TextFileCodecTests {
    @Test func utf8RoundTripsUnchanged() {
        let data = Data("año = \"señal\"\nok\n".utf8)
        let decoded = TextFileCodec.decode(data)
        #expect(decoded.text == "año = \"señal\"\nok\n")
        #expect(decoded.encoding == .utf8(byteOrderMark: false))
        #expect(decoded.lineEnding == .lf)
        #expect(
            TextFileCodec.encode(decoded.text, encoding: decoded.encoding, lineEnding: decoded.lineEnding).0 == data)
    }

    @Test func byteOrderMarkIsHiddenAndRestored() {
        let data = Data([0xEF, 0xBB, 0xBF]) + Data("a,b\n".utf8)
        let decoded = TextFileCodec.decode(data)
        #expect(decoded.text == "a,b\n")
        #expect(decoded.encoding == .utf8(byteOrderMark: true))
        #expect(
            TextFileCodec.encode(decoded.text, encoding: decoded.encoding, lineEnding: decoded.lineEnding).0 == data)
    }

    @Test func crlfIsNormalizedForEditingAndRestoredOnSave() {
        let data = Data("uno\r\ndos\r\ntres\r\n".utf8)
        let decoded = TextFileCodec.decode(data)
        #expect(decoded.text == "uno\ndos\ntres\n")
        #expect(decoded.lineEnding == .crlf)
        let edited = decoded.text + "cuatro\n"
        let saved = TextFileCodec.encode(edited, encoding: decoded.encoding, lineEnding: decoded.lineEnding).0
        #expect(saved == Data("uno\r\ndos\r\ntres\r\ncuatro\r\n".utf8))
    }

    @Test func classicMacLineEndingsAreKept() {
        let data = Data("a\rb\r".utf8)
        let decoded = TextFileCodec.decode(data)
        #expect(decoded.lineEnding == .cr)
        #expect(decoded.text == "a\nb\n")
        #expect(
            TextFileCodec.encode(decoded.text, encoding: decoded.encoding, lineEnding: decoded.lineEnding).0 == data)
    }

    @Test func mostlyLineFeedFilesAreLeftAlone() {
        let data = Data("a\nb\nc\r\n".utf8)
        let decoded = TextFileCodec.decode(data)
        #expect(decoded.lineEnding == .lf)
        #expect(
            TextFileCodec.encode(decoded.text, encoding: decoded.encoding, lineEnding: decoded.lineEnding).0 == data)
    }

    @Test func invalidUTF8FallsBackToLatin1AndRoundTrips() {
        let data = Data([0x63, 0x61, 0x66, 0xE9, 0x0A])
        let decoded = TextFileCodec.decode(data)
        #expect(decoded.encoding == .latin1)
        #expect(decoded.text == "café\n")
        #expect(TextFileCodec.encode(decoded.text, encoding: .latin1, lineEnding: .lf).0 == data)
    }

    @Test func latin1TextThatGainsUnicodeIsSavedAsUTF8() {
        let (data, encoding) = TextFileCodec.encode("€ y 😀", encoding: .latin1, lineEnding: .lf)
        #expect(encoding == .utf8(byteOrderMark: false))
        #expect(String(data: data, encoding: .utf8) == "€ y 😀")
    }

    @Test func utf16WithByteOrderMarkRoundTrips() {
        let data = Data([0xFF, 0xFE]) + ("hola\r\n".data(using: .utf16LittleEndian) ?? Data())
        let decoded = TextFileCodec.decode(data)
        #expect(decoded.encoding == .utf16LittleEndian)
        #expect(decoded.text == "hola\n")
        #expect(
            TextFileCodec.encode(decoded.text, encoding: decoded.encoding, lineEnding: decoded.lineEnding).0 == data)
    }
}
