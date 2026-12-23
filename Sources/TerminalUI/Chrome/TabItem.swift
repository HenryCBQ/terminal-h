import TerminalCore

enum TabStatus: Equatable {
    case idle
    case running
    case failed
}

struct TabItem: Equatable {
    let id: ObjectIdentifier
    let label: TabLabel
    let status: TabStatus
    var isPreview = false
}

enum TabAction: Int, CaseIterable {
    case duplicate
    case keepOpen
    case close
    case closeOthers
    case closeToTheRight

    var title: String {
        switch self {
        case .duplicate: return AppCommand.duplicateTab.title
        case .keepOpen: return "Mantener abierta"
        case .close: return AppCommand.closeTab.title
        case .closeOthers: return "Cerrar las demás"
        case .closeToTheRight: return "Cerrar las de la derecha"
        }
    }

    func isAvailable(at index: Int, in items: [TabItem]) -> Bool {
        switch self {
        case .duplicate, .close: return true
        case .keepOpen: return items[index].isPreview
        case .closeOthers: return items.count > 1
        case .closeToTheRight: return index < items.count - 1
        }
    }
}
