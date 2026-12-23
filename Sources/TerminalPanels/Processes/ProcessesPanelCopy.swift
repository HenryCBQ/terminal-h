import Foundation
import SystemProbe
import TerminalCore

enum ProcessesPanelCopy {
    private static let listedProcessLimit = 8

    static let filter = "Filtrar procesos o puertos"
    static let onlyTerminals = "En tus terminales"
    static let name = "Nombre"
    static let onlyListening = "Con puertos"
    static let onlyListeningToolTip = "Solo procesos con puertos en escucha (TCP o UDP)"
    static let unknown = "—"
    static let unknownToolTip = "macOS no deja medir este proceso (es de otro usuario o del sistema)"
    static let network = "Red"
    static let networkToolTip = "Tráfico de red (recibido + enviado)"
    static let cpu = "CPU"
    static let cpuToolTip = "Uso de CPU en %"
    static let memory = "Memoria"
    static let pid = "PID"
    static let terminate = "Terminar proceso"
    static let terminateApp = "Terminar la app"
    static let forceQuit = "Forzar cierre"
    static let copyPID = "Copiar PID"
    static let cancel = "Cancelar"
    static let terminateDetail = "Recibirá SIGTERM y podrá cerrar con orden."
    static let forceDetail = "Se cerrará de inmediato (SIGKILL) y perderá lo que no haya guardado."
    static let failure = "No se pudo cerrar el proceso"
    static let failureDetail = "Puede que ya no exista o que no tengas permiso para cerrarlo."
    static let terminalTooltip = "Proceso de una de tus terminales"

    static func count(_ value: Int) -> String { value == 1 ? "1 proceso" : "\(value) procesos" }
    static func confirmTerminate(_ name: String, _ pid: Int32) -> String { "¿Terminar «\(name)» (PID \(pid))?" }
    static func confirmForce(_ name: String, _ pid: Int32) -> String {
        "¿Forzar el cierre de «\(name)» (PID \(pid))?"
    }
    static func confirmTerminateApp(_ name: String) -> String { "¿Terminar la app «\(name)»?" }
    static func appDetail(_ processes: [ProcessEntry], total: Int) -> String {
        let listed = processes.prefix(listedProcessLimit).map { "\($0.name) (PID \($0.pid))" }
        let remaining = processes.count - listed.count
        let list = (listed + (remaining > 0 ? ["y \(remaining) más"] : [])).joined(separator: "\n")
        let scope =
            processes.count == total
            ? "Recibirán SIGTERM sus \(count(total)):"
            : "Recibirá SIGTERM su proceso principal; los demás (\(total - processes.count)) suelen cerrarse con él:"
        return scope + "\n" + list
    }
    static func groupToolTip(_ group: ProcessGroup) -> String {
        "\(group.bundle.path)\n\(count(group.members.count))"
    }
    static func portsToolTip(_ ports: [NetworkPort]) -> String {
        "En escucha: " + ProcessListModel.portList(ports, limit: ports.count)
    }
    static func trafficToolTip(received: Double, sent: Double) -> String {
        "↓ \(ByteFormat.rate(received))  ↑ \(ByteFormat.rate(sent))"
    }
}
