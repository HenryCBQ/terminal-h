public struct SidebarContext: Equatable, Sendable {
    public var title: String
    public var workingDirectory: String?
    public var runningProcess: String?
    public var terminalProcessIDs: [Int32]

    public init(
        title: String, workingDirectory: String?, runningProcess: String?, terminalProcessIDs: [Int32] = []
    ) {
        self.title = title
        self.workingDirectory = workingDirectory
        self.runningProcess = runningProcess
        self.terminalProcessIDs = terminalProcessIDs
    }

    public static let empty = SidebarContext(title: "", workingDirectory: nil, runningProcess: nil)
}
