import AppKit
import InterfaceKit

@MainActor
final class FileOperations {
    private static let nameFieldWidth: CGFloat = 260

    private let window: () -> NSWindow?
    private let onFinish: () -> Void

    init(window: @escaping () -> NSWindow?, onFinish: @escaping () -> Void) {
        self.window = window
        self.onFinish = onFinish
    }

    func createFile(in directory: URL, then open: @escaping (URL) -> Void) {
        askForName(title: FilesPanelCopy.newFile, initial: "") { [weak self] name in
            let url = directory.appendingPathComponent(name)
            self?.perform(creating: url) {
                try Data().write(to: url, options: .withoutOverwriting)
                open(url)
            }
        }
    }

    func createFolder(in directory: URL) {
        askForName(title: FilesPanelCopy.newFolder, initial: "") { [weak self] name in
            let url = directory.appendingPathComponent(name, isDirectory: true)
            self?.perform {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
            }
        }
    }

    func rename(_ url: URL) {
        askForName(title: FilesPanelCopy.rename, initial: url.lastPathComponent) { [weak self] name in
            let target = url.deletingLastPathComponent().appendingPathComponent(name)
            self?.perform(creating: target) { try FileManager.default.moveItem(at: url, to: target) }
        }
    }

    func moveToTrash(_ url: URL) {
        perform { try FileManager.default.trashItem(at: url, resultingItemURL: nil) }
    }

    private func perform(creating target: URL? = nil, _ operation: () throws -> Void) {
        if let target, FileManager.default.fileExists(atPath: target.path) {
            NSSound.beep()
            return
        }
        do {
            try operation()
            onFinish()
        } catch {
            guard let window = window() else { return }
            NSAlert(error: error).beginSheetModal(for: window)
        }
    }

    private func askForName(title: String, initial: String, then action: @escaping (String) -> Void) {
        guard let window = window() else { return }
        let prompt = NSAlert.Prompt(
            title: title, initial: initial, accept: FilesPanelCopy.accept, cancel: FilesPanelCopy.cancel,
            width: Self.nameFieldWidth)
        NSAlert.ask(prompt, in: window) { answer in
            let name = answer.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty, !name.contains("/"), name != initial { action(name) }
        }
    }
}
