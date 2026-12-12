import Testing
@testable import SystemProbe

struct ByteFormatTests {
    @Test(arguments: [
        (UInt64(0), "0 B"),
        (999, "999 B"),
        (1_000, "1,0 KB"),
        (512_000, "512 KB"),
        (99_960, "100 KB"),
        (999_600, "1,0 MB"),
        (12_345_678, "12,3 MB"),
        (1_234_567_890, "1,2 GB"),
        (2_000_000_000_000, "2,0 TB"),
    ])
    func formatsSizes(bytes: UInt64, expected: String) {
        #expect(ByteFormat.string(bytes) == expected)
    }

    @Test func formatsRates() {
        #expect(ByteFormat.rate(3_400_000) == "3,4 MB/s")
        #expect(ByteFormat.rate(-5) == "0 B/s")
        #expect(ByteFormat.rate(.nan) == "0 B/s")
    }
}
