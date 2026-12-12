public struct SidebarContext: Equatable, Sendable {
    public var title: String
    public var workingDirectory: String?
    public var runningProcess: String?

    public init(title: String, workingDirectory: String?, runningProcess: String?) {
        self.title = title
        self.workingDirectory = workingDirectory
        self.runningProcess = runningProcess
    }

    public static let empty = SidebarContext(title: "", workingDirectory: nil, runningProcess: nil)
}
