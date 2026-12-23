import Foundation
import TerminalCore

struct ShellLaunch: Equatable {
    let path: String
    let arguments: [String]
    let environment: [String: String]
    let workingDirectory: String
}

enum ShellLaunchBuilder {
    static let fallbackShell = "/bin/zsh"
    static let fallbackLanguage = "en_US.UTF-8"
    static let terminfoName = "xterm-ghostty"
    static let portableTerm = "xterm-256color"
    static let systemBash = "/bin/bash"
    static let listColors = "ExGxcxdxCxegedabagacad"

    static func make(
        config: AppConfig,
        baseEnvironment: [String: String],
        resourcesDirectory: URL?,
        workingDirectory: String?,
        userShell: String?,
        homeDirectory: String,
        promptFile: String? = nil,
        fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }
    ) -> ShellLaunch {
        let shell = [config.shell, userShell].compactMap { $0 }.first { !$0.isEmpty } ?? fallbackShell
        let shellName = (shell as NSString).lastPathComponent
        var environment = baseEnvironment
        environment["TERM_PROGRAM"] = "terminal-h"
        environment["SHELL"] = shell
        environment["COLORTERM"] = "truecolor"
        if environment["LANG"]?.isEmpty ?? true { environment["LANG"] = fallbackLanguage }
        if environment["CLICOLOR"] == nil { environment["CLICOLOR"] = "1" }
        if environment["LSCOLORS"] == nil { environment["LSCOLORS"] = listColors }

        let terminfo = resourcesDirectory?.appendingPathComponent("terminfo").path
        if let terminfo, fileExists(terminfo) {
            environment["TERM"] = terminfoName
            environment["TERMINFO"] = terminfo
        } else {
            environment["TERM"] = portableTerm
        }

        var arguments = ["-" + shellName]
        let integration = resourcesDirectory?.appendingPathComponent("shell-integration").path
        if config.shellIntegration, let integration, fileExists(integration) {
            environment["GHOSTTY_RESOURCES_DIR"] = (integration as NSString).deletingLastPathComponent
            environment["GHOSTTY_SHELL_FEATURES"] = [
                "cursor:\(config.cursorBlink ? "blink" : "steady")", "sudo", "title",
            ]
            .joined(separator: ",")
            let promptHooks = resourcesDirectory?.appendingPathComponent("shell").path
            func promptHook(_ relative: String) -> String? {
                guard promptFile != nil, let promptHooks else { return nil }
                let path = promptHooks + "/" + relative
                return fileExists(path) ? path : nil
            }
            switch shellName {
            case "zsh":
                if let original = baseEnvironment["ZDOTDIR"] { environment["GHOSTTY_ZSH_ZDOTDIR"] = original }
                environment["ZDOTDIR"] = integration + "/zsh"
                if let promptFile, let hook = promptHook("zsh") {
                    environment["TERMINAL_H_GHOSTTY_ZDOTDIR"] = integration + "/zsh"
                    environment["TERMINAL_H_PROMPT_FILE"] = promptFile
                    environment["ZDOTDIR"] = hook
                }
            case "bash" where shell != systemBash:
                arguments.append("--posix")
                environment["GHOSTTY_BASH_INJECT"] = "1"
                if let original = baseEnvironment["ENV"] { environment["GHOSTTY_BASH_ENV"] = original }
                environment["ENV"] = integration + "/bash/ghostty.bash"
                if baseEnvironment["HISTFILE"] == nil {
                    environment["HISTFILE"] = homeDirectory + "/.bash_history"
                    environment["GHOSTTY_BASH_UNEXPORT_HISTFILE"] = "1"
                }
                if let promptFile, let hook = promptHook("bash/terminal-h.bash") {
                    environment["TERMINAL_H_GHOSTTY_BASH"] = integration + "/bash/ghostty.bash"
                    environment["TERMINAL_H_PROMPT_FILE"] = promptFile
                    environment["ENV"] = hook
                }
            case "fish":
                let existing = baseEnvironment["XDG_DATA_DIRS"] ?? "/usr/local/share:/usr/share"
                environment["XDG_DATA_DIRS"] = integration + ":" + existing
                environment["GHOSTTY_SHELL_INTEGRATION_XDG_DIR"] = integration
                if let promptFile, let promptHooks, promptHook("fish/vendor_conf.d/00-terminal-h.fish") != nil {
                    environment["XDG_DATA_DIRS"] = promptHooks + ":" + integration + ":" + existing
                    environment["TERMINAL_H_FISH_XDG_DIR"] = promptHooks
                    environment["TERMINAL_H_PROMPT_FILE"] = promptFile
                }
            default:
                break
            }
        }

        let directory = workingDirectory.flatMap { fileExists($0) ? $0 : nil } ?? homeDirectory
        return ShellLaunch(path: shell, arguments: arguments, environment: environment, workingDirectory: directory)
    }
}
