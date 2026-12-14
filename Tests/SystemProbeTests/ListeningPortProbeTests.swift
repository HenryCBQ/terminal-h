import Darwin
import Testing

@testable import SystemProbe

struct ListeningPortProbeTests {
    private struct ListeningSocket {
        let descriptor: Int32
        let port: UInt16
    }

    private func openListeningSocket(type: Int32 = SOCK_STREAM) throws -> ListeningSocket {
        let descriptor = socket(AF_INET, type, 0)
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
        if type == SOCK_STREAM { try #require(listen(descriptor, 1) == 0) }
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
        #expect(ports.contains(NetworkPort(listening.port, .tcp)))
        #expect(ports == ports.sorted())
        let byPID = ListeningPortProbe.listeningPorts(of: [getpid()])
        #expect(byPID[getpid()]?.contains(NetworkPort(listening.port)) == true)
    }

    @Test func reportsABoundUDPPort() throws {
        let bound = try openListeningSocket(type: SOCK_DGRAM)
        defer { close(bound.descriptor) }
        let ports = ListeningPortProbe.listeningPorts(of: getpid())
        #expect(ports.contains(NetworkPort(bound.port, .udp)))
        #expect(!ports.contains(NetworkPort(bound.port, .tcp)))
    }

    @Test func forgetsAPortOnceTheSocketCloses() throws {
        let listening = try openListeningSocket()
        close(listening.descriptor)
        #expect(!ListeningPortProbe.listeningPorts(of: getpid()).contains(NetworkPort(listening.port)))
    }

    @Test func ignoresInvalidProcesses() {
        #expect(ListeningPortProbe.listeningPorts(of: -1).isEmpty)
        #expect(ListeningPortProbe.listeningPorts(of: [0, -5]).isEmpty)
    }
}
