import Darwin
import Testing

@testable import SystemProbe

struct ListeningPortProbeTests {
    private struct ListeningSocket {
        let descriptor: Int32
        let port: UInt16
    }

    private func openListeningSocket() throws -> ListeningSocket {
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        try #require(descriptor >= 0)
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = 0
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(descriptor, $0, length) }
        }
        try #require(bound == 0)
        try #require(listen(descriptor, 1) == 0)
        var actual = sockaddr_in()
        var actualLength = length
        let named = withUnsafeMutablePointer(to: &actual) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { getsockname(descriptor, $0, &actualLength) }
        }
        try #require(named == 0)
        return ListeningSocket(descriptor: descriptor, port: UInt16(bigEndian: actual.sin_port))
    }

    @Test func reportsAPortThisProcessListensOn() throws {
        let listening = try openListeningSocket()
        defer { close(listening.descriptor) }
        let ports = ListeningPortProbe.listeningPorts(of: getpid())
        #expect(ports.contains(listening.port))
        #expect(ports == ports.sorted())
        let byPID = ListeningPortProbe.listeningPorts(of: [getpid()])
        #expect(byPID[getpid()]?.contains(listening.port) == true)
    }

    @Test func forgetsAPortOnceTheSocketCloses() throws {
        let listening = try openListeningSocket()
        close(listening.descriptor)
        #expect(!ListeningPortProbe.listeningPorts(of: getpid()).contains(listening.port))
    }

    @Test func ignoresInvalidProcesses() {
        #expect(ListeningPortProbe.listeningPorts(of: -1).isEmpty)
        #expect(ListeningPortProbe.listeningPorts(of: [0, -5]).isEmpty)
    }
}
