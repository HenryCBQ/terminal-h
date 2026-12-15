public struct SidebarContext: Equatable, Sendable {
    public var workingDirectory: String?
    public var terminalProcessIDs: [Int32]
    public var paneID: Int?
    public var documentPath: String?

    public init(
        workingDirectory: String?, terminalProcessIDs: [Int32] = [],
        paneID: Int? = nil, documentPath: String? = nil
    ) {
        self.workingDirectory = workingDirectory
        self.terminalProcessIDs = terminalProcessIDs
        self.paneID = paneID
        self.documentPath = documentPath
    }

    public static let empty = SidebarContext(workingDirectory: nil)
}
