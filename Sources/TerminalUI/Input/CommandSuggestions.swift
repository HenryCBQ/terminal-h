import AppKit
import TerminalCore

final class CommandSuggestions {
    struct Request {
        let text: String
        let caret: Int
        let workingDirectory: String?
    }

    private enum Mode {
        case history([String])
        case completion([CompletionCandidate], CompletionToken)
    }

    private static let queue = DispatchQueue(label: "terminal-h.completion", qos: .userInitiated)

    let list = SuggestionListView()
    var font: NSFont
    var onChange: (() -> Void)?
    var onUseCommand: ((String) -> Void)?
    var onInsert: ((_ insertion: String, _ token: CompletionToken) -> Void)?
    var onChosen: (() -> Void)?
    private let history: CommandHistory
    private var mode: Mode?
    private var completionGeneration = 0
    private var historyGeneration = 0

    init(history: CommandHistory, font: NSFont) {
        self.history = history
        self.font = font
        list.isHidden = true
        list.onChoose = { [weak self] index in self?.choose(index) }
    }

    var isOpen: Bool { mode != nil }

    var isShowingHistory: Bool {
        if case .history = mode { return true }
        return false
    }

    var hasSelection: Bool { isOpen && list.selectedIndex >= 0 }

    func chooseSelected() { choose(list.selectedIndex) }

    func close() {
        guard isOpen else { return }
        mode = nil
        list.isHidden = true
        onChange?()
    }

    func cancelCompletion() { completionGeneration += 1 }

    func toggleHistory(matching query: String) {
        if isShowingHistory { return close() }
        history.loadIfNeeded()
        showHistory(history.list.matches(query))
    }

    func textDidChange(to query: String) {
        switch mode {
        case .history: refreshHistory(matching: query)
        case .completion: close()
        case nil: break
        }
    }

    func complete(_ request: Request, isCurrent: @escaping () -> Bool) {
        let token = CommandCompletion.token(in: request.text, caret: request.caret)
        let commands = history.commandNames
        completionGeneration += 1
        let generation = completionGeneration
        Self.queue.async { [weak self] in
            let candidates = CommandCompletion.candidates(
                for: token, workingDirectory: request.workingDirectory, commands: commands)
            DispatchQueue.main.async {
                guard let self, generation == self.completionGeneration, isCurrent() else { return }
                self.present(candidates, for: token)
            }
        }
    }

    private func refreshHistory(matching query: String) {
        historyGeneration += 1
        let generation = historyGeneration
        let entries = history.list
        Self.queue.async { [weak self] in
            let matches = entries.matches(query)
            DispatchQueue.main.async {
                guard let self, self.historyGeneration == generation, self.isShowingHistory else { return }
                self.showHistory(matches)
            }
        }
    }

    private func showHistory(_ commands: [String]) {
        let items = commands.map { command -> SuggestionItem in
            var failed = false
            if case .failed = history.outcome(of: command) { failed = true }
            return SuggestionItem(
                title: command, detail: failed ? "falló" : "",
                symbol: failed ? "xmark.circle" : "clock.arrow.circlepath", isWarning: failed)
        }
        open(
            .history(commands),
            title: commands.isEmpty ? "HISTORIAL · sin coincidencias" : "HISTORIAL · ↵ usar · esc cerrar",
            items: items)
    }

    private func present(_ candidates: [CompletionCandidate], for token: CompletionToken) {
        guard let first = candidates.first else {
            NSSound.beep()
            return
        }
        if candidates.count == 1 {
            onInsert?(first.insertion, token)
            return
        }
        let common = CommandCompletion.commonPrefix(candidates.map(\.insertion))
        if common.count > CommandCompletion.escaped(token.text).count {
            onInsert?(common, token)
            return
        }
        let fileSymbol = token.isCommandPosition ? "terminal" : "doc"
        let items = candidates.map {
            SuggestionItem(
                title: $0.display, detail: $0.isDirectory ? "carpeta" : "",
                symbol: $0.isDirectory ? "folder" : fileSymbol, isWarning: false)
        }
        open(.completion(candidates, token), title: "COMPLETAR · ↵ elegir · esc cerrar", items: items)
    }

    private func open(_ newMode: Mode, title: String, items: [SuggestionItem]) {
        mode = newMode
        list.show(title: title, items: items, font: font)
        list.isHidden = false
        onChange?()
    }

    private func choose(_ index: Int) {
        switch mode {
        case .history(let commands):
            guard commands.indices.contains(index) else { return }
            close()
            onUseCommand?(commands[index])
        case .completion(let candidates, let token):
            guard candidates.indices.contains(index) else { return }
            close()
            onInsert?(candidates[index].insertion, token)
        case nil:
            break
        }
        onChosen?()
    }
}
