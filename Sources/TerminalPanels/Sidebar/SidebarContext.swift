public struct SidebarContext: Equatable, Sendable {
    public var title: String
    public var workingDirectory: String?
    public var runningProcess: String?
    public var terminalProcessIDs: [Int32]
    public var paneID: Int?
    public var documentPath: String?

    public init(
        title: String, workingDirectory: String?, runningProcess: String?, terminalProcessIDs: [Int32] = [],
        paneID: Int? = nil, documentPath: String? = nil
    ) {
        self.title = title
        self.workingDirectory = workingDirectory
        self.runningProcess = runningProcess
        self.terminalProcessIDs = terminalProcessIDs
        self.paneID = paneID
        self.documentPath = documentPath
    }

    public static let empty = SidebarContext(title: "", workingDirectory: nil, runningProcess: nil)
}
