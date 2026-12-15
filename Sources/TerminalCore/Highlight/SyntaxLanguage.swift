import Foundation

public enum SyntaxLanguage: String, CaseIterable, Sendable {
    case swift, javascript, typescript, python, go, rust, c, cpp, java, kotlin, csharp, ruby, php, shell, sql
    case html, xml, css, json, yaml, toml, ini, dotenv, markdown, dockerfile, makefile, lua, diff, plain

    public static func detect(fileName: String, firstLine: String?) -> SyntaxLanguage {
        let name = (fileName as NSString).lastPathComponent
        let lowered = name.lowercased()
        if let special = specialNames[lowered] { return special }
        if lowered == ".env" || lowered.hasPrefix(".env.") { return .dotenv }
        if lowered.hasPrefix("dockerfile.") || lowered.hasSuffix(".dockerfile") { return .dockerfile }
        if let dot = lowered.lastIndex(of: "."), dot != lowered.startIndex {
            let fileExtension = String(lowered[lowered.index(after: dot)...])
            if let language = extensions[fileExtension] { return language }
        }
        if let firstLine, let language = fromShebang(firstLine) { return language }
        return .plain
    }

    public var lineCommentPrefix: String? {
        switch self {
        case .swift, .javascript, .typescript, .go, .rust, .c, .cpp, .java, .kotlin, .csharp, .php: return "//"
        case .python, .ruby, .shell, .yaml, .toml, .dotenv, .dockerfile, .makefile: return "#"
        case .sql, .lua: return "--"
        case .ini: return ";"
        case .html, .xml, .css, .json, .markdown, .diff, .plain: return nil
        }
    }

    public var pairsQuotes: Bool {
        switch self {
        case .markdown, .diff, .plain: return false
        default: return true
        }
    }

    public var displayName: String {
        switch self {
        case .swift: return "Swift"
        case .javascript: return "JavaScript"
        case .typescript: return "TypeScript"
        case .python: return "Python"
        case .go: return "Go"
        case .rust: return "Rust"
        case .c: return "C"
        case .cpp: return "C++"
        case .java: return "Java"
        case .kotlin: return "Kotlin"
        case .csharp: return "C#"
        case .ruby: return "Ruby"
        case .php: return "PHP"
        case .shell: return "Shell"
        case .sql: return "SQL"
        case .html: return "HTML"
        case .xml: return "XML"
        case .css: return "CSS"
        case .json: return "JSON"
        case .yaml: return "YAML"
        case .toml: return "TOML"
        case .ini: return "INI"
        case .dotenv: return "Variables de entorno"
        case .markdown: return "Markdown"
        case .dockerfile: return "Dockerfile"
        case .makefile: return "Makefile"
        case .lua: return "Lua"
        case .diff: return "Diff"
        case .plain: return "Texto"
        }
    }

    static func fromFenceInfo(_ info: String) -> SyntaxLanguage? {
        let word = info.split(whereSeparator: { $0 == " " || $0 == "{" || $0 == "," }).first.map(String.init) ?? ""
        let lowered = word.lowercased()
        if lowered.isEmpty { return nil }
        if let language = fenceAliases[lowered] { return language }
        if let language = extensions[lowered] { return language }
        if let language = SyntaxLanguage(rawValue: lowered), language != .plain { return language }
        return nil
    }

    private static func fromShebang(_ line: String) -> SyntaxLanguage? {
        guard line.hasPrefix("#!") else { return nil }
        let parts = line.dropFirst(2).split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard var program = parts.first.map({ ($0 as NSString).lastPathComponent }) else { return nil }
        if program == "env" {
            guard let next = parts.dropFirst().first(where: { !$0.hasPrefix("-") }) else { return nil }
            program = next
        }
        let interpreters: [(prefix: String, language: SyntaxLanguage)] = [
            ("bash", .shell), ("zsh", .shell), ("sh", .shell), ("dash", .shell), ("ksh", .shell), ("fish", .shell),
            ("python", .python), ("node", .javascript), ("deno", .typescript), ("bun", .javascript),
            ("ts-node", .typescript), ("ruby", .ruby), ("php", .php), ("lua", .lua), ("swift", .swift),
            ("make", .makefile),
        ]
        for interpreter in interpreters where program.hasPrefix(interpreter.prefix) {
            return interpreter.language
        }
        return nil
    }

    private static let specialNames: [String: SyntaxLanguage] = [
        "dockerfile": .dockerfile, "containerfile": .dockerfile, "makefile": .makefile, "gnumakefile": .makefile,
        ".zshrc": .shell, ".zshenv": .shell, ".zprofile": .shell, ".zlogin": .shell, ".zlogout": .shell,
        ".bashrc": .shell, ".bash_profile": .shell, ".bash_login": .shell, ".bash_logout": .shell,
        ".profile": .shell, ".gitignore": .ini, ".editorconfig": .ini, ".gitconfig": .ini, ".gitattributes": .ini,
        ".npmrc": .ini, "cargo.lock": .toml, "package.json": .json, "brewfile": .ruby, "gemfile": .ruby,
        "rakefile": .ruby, "podfile": .ruby, "pipfile": .toml,
    ]

    private static let fenceAliases: [String: SyntaxLanguage] = [
        "sh": .shell, "bash": .shell, "zsh": .shell, "console": .shell, "shell": .shell, "js": .javascript,
        "ts": .typescript, "py": .python, "rb": .ruby, "rs": .rust, "golang": .go, "c++": .cpp, "objc": .c,
        "docker": .dockerfile, "make": .makefile, "yml": .yaml, "env": .dotenv, "md": .markdown, "patch": .diff,
    ]

    private static let extensions: [String: SyntaxLanguage] = [
        "swift": .swift, "js": .javascript, "mjs": .javascript, "cjs": .javascript, "jsx": .javascript,
        "ts": .typescript, "tsx": .typescript, "mts": .typescript, "cts": .typescript, "py": .python,
        "pyi": .python, "pyw": .python, "go": .go, "rs": .rust, "c": .c, "h": .c, "m": .c, "cc": .cpp,
        "cpp": .cpp, "cxx": .cpp, "hpp": .cpp, "hh": .cpp, "hxx": .cpp, "mm": .cpp, "java": .java, "kt": .kotlin,
        "kts": .kotlin, "gradle": .kotlin, "cs": .csharp, "rb": .ruby, "rake": .ruby, "gemspec": .ruby,
        "php": .php, "sh": .shell, "bash": .shell, "zsh": .shell, "fish": .shell, "ksh": .shell,
        "command": .shell, "sql": .sql, "html": .html, "htm": .html, "xhtml": .html, "vue": .html,
        "svelte": .html, "xml": .xml, "plist": .xml, "svg": .xml, "xsd": .xml, "xsl": .xml, "storyboard": .xml,
        "xib": .xml, "entitlements": .xml, "css": .css, "scss": .css, "sass": .css, "less": .css, "json": .json,
        "jsonc": .json, "json5": .json, "geojson": .json, "webmanifest": .json, "yaml": .yaml, "yml": .yaml,
        "toml": .toml, "ini": .ini, "cfg": .ini, "conf": .ini, "properties": .ini, "md": .markdown,
        "markdown": .markdown, "mdown": .markdown, "mkd": .markdown, "lua": .lua, "diff": .diff, "patch": .diff,
        "mk": .makefile, "env": .dotenv, "dockerfile": .dockerfile,
    ]
}
