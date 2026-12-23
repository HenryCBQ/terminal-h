import AppKit
import TerminalCore

enum MainMenu {
    static let lastTabTag = 9

    static func build(target: AppDelegate) -> NSMenu {
        let main = NSMenu()

        let app = submenu(in: main, title: "terminal-h")
        app.addItem(
            withTitle: "Acerca de terminal-h",
            action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        app.addItem(.separator())
        add(.openConfig, to: app, target: target)
        add(.openSnippets, to: app, target: target)
        add(.reloadConfig, to: app, target: target)
        app.addItem(.separator())
        app.addItem(withTitle: "Ocultar terminal-h", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        app.addItem(
            item("Ocultar otros", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]))
        app.addItem(.separator())
        app.addItem(
            withTitle: "Salir de terminal-h", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")

        let shell = submenu(in: main, title: "Shell")
        [AppCommand.newWindow, .newTab, .duplicateTab].forEach { add($0, to: shell, target: target) }
        shell.addItem(.separator())
        [AppCommand.splitRight, .splitDown, .nextPane, .previousPane].forEach { add($0, to: shell, target: target) }
        shell.addItem(.separator())
        [AppCommand.openFile, .searchFiles, .saveFile].forEach { add($0, to: shell, target: target) }
        shell.addItem(.separator())
        [AppCommand.closePane, .closeTab].forEach { add($0, to: shell, target: target) }

        let edit = submenu(in: main, title: "Edición")
        edit.addItem(withTitle: "Deshacer", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(item("Rehacer", Selector(("redo:")), "z", [.command, .shift]))
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cortar", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copiar", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Pegar", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Seleccionar todo", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.addItem(.separator())
        [AppCommand.find, .findNext, .findPrevious].forEach { add($0, to: edit, target: target) }
        edit.addItem(.separator())
        [AppCommand.showHistory, .clearScreen].forEach { add($0, to: edit, target: target) }

        let blocks = submenu(in: main, title: "Bloques")
        [AppCommand.previousBlock, .nextBlock].forEach { add($0, to: blocks, target: target) }
        blocks.addItem(.separator())
        [AppCommand.copyBlockOutput, .copyBlockCommand].forEach { add($0, to: blocks, target: target) }

        let view = submenu(in: main, title: "Ver")
        add(.showPalette, to: view, target: target)
        hideAlternate(add(.showPalette, to: view, target: target, override: KeyShortcut("p", [.command, .shift])))
        add(.toggleSidebar, to: view, target: target)
        [AppCommand.showFiles, .showSystem, .showProcesses, .showApps].forEach { add($0, to: view, target: target) }
        view.addItem(.separator())
        let themes = NSMenu(title: "Tema")
        for theme in ThemePalette.all {
            let themeItem = NSMenuItem(
                title: theme.name, action: #selector(AppDelegate.chooseTheme(_:)), keyEquivalent: "")
            themeItem.representedObject = theme.id
            themeItem.target = target
            themes.addItem(themeItem)
        }
        let themeHolder = NSMenuItem(title: "Tema", action: nil, keyEquivalent: "")
        themeHolder.submenu = themes
        view.addItem(themeHolder)
        view.addItem(.separator())
        add(.increaseFontSize, to: view, target: target)
        hideAlternate(add(.increaseFontSize, to: view, target: target, override: KeyShortcut("=")))
        add(.decreaseFontSize, to: view, target: target)
        add(.resetFontSize, to: view, target: target)
        view.addItem(.separator())
        view.addItem(
            item("Pantalla completa", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]))

        let window = submenu(in: main, title: "Ventana")
        window.addItem(withTitle: "Minimizar", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        window.addItem(.separator())
        [AppCommand.nextTab, .previousTab].forEach { add($0, to: window, target: target) }
        for number in 1...lastTabTag {
            let title = number == lastTabTag ? "Última pestaña" : "Pestaña \(number)"
            let tabItem = item(title, #selector(AppDelegate.selectTabByNumber(_:)), "\(number)", [.command])
            tabItem.tag = number
            tabItem.target = target
            window.addItem(tabItem)
        }
        NSApp.windowsMenu = window
        return main
    }

    private static func submenu(in main: NSMenu, title: String) -> NSMenu {
        let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let menu = NSMenu(title: title)
        holder.submenu = menu
        main.addItem(holder)
        return menu
    }

    private static func hideAlternate(_ menuItem: NSMenuItem) {
        menuItem.isHidden = true
        menuItem.allowsKeyEquivalentWhenHidden = true
    }

    @discardableResult
    private static func add(
        _ command: AppCommand, to menu: NSMenu, target: AppDelegate, override shortcut: KeyShortcut? = nil
    ) -> NSMenuItem {
        let binding = shortcut ?? command.shortcut
        let menuItem = item(
            command.title, #selector(AppDelegate.performMenuCommand(_:)), binding?.key ?? "",
            binding.map { modifierFlags($0.modifiers) } ?? [])
        menuItem.representedObject = command.rawValue
        menuItem.target = target
        menu.addItem(menuItem)
        return menuItem
    }

    private static func item(
        _ title: String, _ action: Selector, _ key: String, _ modifiers: NSEvent.ModifierFlags
    ) -> NSMenuItem {
        let menuItem = NSMenuItem(title: title, action: action, keyEquivalent: key)
        menuItem.keyEquivalentModifierMask = modifiers
        return menuItem
    }

    private static func modifierFlags(_ modifiers: Set<KeyShortcut.Modifier>) -> NSEvent.ModifierFlags {
        var flags = NSEvent.ModifierFlags()
        if modifiers.contains(.command) { flags.insert(.command) }
        if modifiers.contains(.shift) { flags.insert(.shift) }
        if modifiers.contains(.option) { flags.insert(.option) }
        if modifiers.contains(.control) { flags.insert(.control) }
        return flags
    }
}
