import Foundation
import Testing
import TerminalCore
@testable import TerminalEngine

struct ShellLaunchTests {
    private let resources = URL(fileURLWithPath: "/App/Resources")

    private func make(
        _ config: AppConfig = .defaults, environment: [String: String] = [:], workingDirectory: String? = nil,
        promptFile: String? = nil, existing: Set<String>
    ) -> ShellLaunch {
        ShellLaunchBuilder.make(
            config: config, baseEnvironment: environment, resourcesDirectory: resources,
            workingDirectory: workingDirectory, userShell: "/bin/zsh", homeDirectory: "/Users/me",
            promptFile: promptFile, fileExists: { existing.contains($0) })
    }

    @Test func promptFileRoutesZshThroughThePromptHook() {
        let launch = make(
            promptFile: "/tmp/prompt", existing: ["/App/Resources/shell-integration", "/App/Resources/shell/zsh"])
        #expect(launch.environment["ZDOTDIR"] == "/App/Resources/shell/zsh")
        #expect(launch.environment["TERMINAL_H_GHOSTTY_ZDOTDIR"] == "/App/Resources/shell-integration/zsh")
        #expect(launch.environment["TERMINAL_H_PROMPT_FILE"] == "/tmp/prompt")

        let withoutHook = make(promptFile: "/tmp/prompt", existing: ["/App/Resources/shell-integration"])
        #expect(withoutHook.environment["ZDOTDIR"] == "/App/Resources/shell-integration/zsh")
        #expect(withoutHook.environment["TERMINAL_H_PROMPT_FILE"] == nil)
    }

    @Test func loginShellWithBundledTerminfoAndZshIntegration() {
        let launch = make(
            environment: ["ZDOTDIR": "/custom"],
            existing: ["/App/Resources/terminfo", "/App/Resources/shell-integration"])
        #expect(launch.path == "/bin/zsh")
        #expect(launch.arguments == ["-zsh"])
        #expect(launch.environment["TERM"] == "xterm-ghostty")
        #expect(launch.environment["TERMINFO"] == "/App/Resources/terminfo")
        #expect(launch.environment["TERM_PROGRAM"] == "terminal-h")
        #expect(launch.environment["ZDOTDIR"] == "/App/Resources/shell-integration/zsh")
        #expect(launch.environment["GHOSTTY_ZSH_ZDOTDIR"] == "/custom")
        #expect(launch.environment["GHOSTTY_SHELL_FEATURES"] == "cursor:blink,sudo,title")
        #expect(launch.environment["LANG"] == "en_US.UTF-8")
        #expect(launch.workingDirectory == "/Users/me")
    }

    @Test func withoutResourcesFallsBackToPortableTerm() {
        var config = AppConfig.defaults
        config.shell = "/opt/homebrew/bin/fish"
        config.shellIntegration = false
        let launch = make(config, environment: ["LANG": "es_ES.UTF-8"], workingDirectory: "/tmp", existing: ["/tmp"])
        #expect(launch.path == "/opt/homebrew/bin/fish")
        #expect(launch.arguments == ["-fish"])
        #expect(launch.environment["TERM"] == "xterm-256color")
        #expect(launch.environment["ZDOTDIR"] == nil)
        #expect(launch.environment["LANG"] == "es_ES.UTF-8")
        #expect(launch.workingDirectory == "/tmp")
    }

    @Test func homebrewBashIsInjectedButSystemBashIsLeftAlone() {
        var config = AppConfig.defaults
        config.shell = "/opt/homebrew/bin/bash"
        let integration: Set<String> = ["/App/Resources/shell-integration"]
        let injected = make(config, existing: integration)
        #expect(injected.arguments == ["-bash", "--posix"])
        #expect(injected.environment["ENV"] == "/App/Resources/shell-integration/bash/ghostty.bash")
        #expect(injected.environment["GHOSTTY_BASH_INJECT"] == "1")
        #expect(injected.environment["HISTFILE"] == "/Users/me/.bash_history")

        config.shell = "/bin/bash"
        let system = make(config, existing: integration)
        #expect(system.arguments == ["-bash"])
        #expect(system.environment["ENV"] == nil)
    }

    @Test func promptFileRoutesBashThroughThePromptHook() {
        var config = AppConfig.defaults
        config.shell = "/opt/homebrew/bin/bash"
        let launch = make(
            config, promptFile: "/tmp/prompt",
            existing: ["/App/Resources/shell-integration", "/App/Resources/shell/bash/terminal-h.bash"])
        #expect(launch.environment["ENV"] == "/App/Resources/shell/bash/terminal-h.bash")
        #expect(launch.environment["TERMINAL_H_GHOSTTY_BASH"] == "/App/Resources/shell-integration/bash/ghostty.bash")
        #expect(launch.environment["TERMINAL_H_PROMPT_FILE"] == "/tmp/prompt")
        #expect(launch.environment["GHOSTTY_BASH_INJECT"] == "1")

        config.shell = "/bin/bash"
        let system = make(
            config, promptFile: "/tmp/prompt",
            existing: ["/App/Resources/shell-integration", "/App/Resources/shell/bash/terminal-h.bash"])
        #expect(system.environment["TERMINAL_H_PROMPT_FILE"] == nil)
    }

    @Test func promptFileAddsTheFishHookToTheDataDirectories() {
        var config = AppConfig.defaults
        config.shell = "/opt/homebrew/bin/fish"
        let launch = make(
            config, environment: ["XDG_DATA_DIRS": "/usr/share"], promptFile: "/tmp/prompt",
            existing: [
                "/App/Resources/shell-integration", "/App/Resources/shell/fish/vendor_conf.d/00-terminal-h.fish",
            ])
        #expect(
            launch.environment["XDG_DATA_DIRS"] == "/App/Resources/shell:/App/Resources/shell-integration:/usr/share")
        #expect(launch.environment["TERMINAL_H_FISH_XDG_DIR"] == "/App/Resources/shell")
        #expect(launch.environment["GHOSTTY_SHELL_INTEGRATION_XDG_DIR"] == "/App/Resources/shell-integration")
        #expect(launch.environment["TERMINAL_H_PROMPT_FILE"] == "/tmp/prompt")

        let plain = make(
            config, environment: ["XDG_DATA_DIRS": "/usr/share"], existing: ["/App/Resources/shell-integration"])
        #expect(plain.environment["XDG_DATA_DIRS"] == "/App/Resources/shell-integration:/usr/share")
        #expect(plain.environment["TERMINAL_H_PROMPT_FILE"] == nil)
    }

    @Test func listingsAreColouredUnlessTheUserChoseOtherwise() {
        let launch = make(existing: [])
        #expect(launch.environment["CLICOLOR"] == "1")
        #expect(launch.environment["LSCOLORS"] == ShellLaunchBuilder.listColors)
        let own = make(environment: ["CLICOLOR": "", "LSCOLORS": "exfxcxdxbxegedabagacad"], existing: [])
        #expect(own.environment["CLICOLOR"] == "")
        #expect(own.environment["LSCOLORS"] == "exfxcxdxbxegedabagacad")
    }
}
