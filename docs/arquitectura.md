# Arquitectura

terminal-h es un paquete de SwiftPM con cinco módulos. Cada uno solo conoce a los que están a su derecha:

```
TerminalH  ──▶  TerminalUI  ──▶  TerminalEngine  ──▶  TerminalPty  ·  TerminalCore
(arranque)      (ventanas)       (el motor)           (C: forkpty)     (lógica pura)
```

## Módulos

| Módulo           | Qué contiene                                                                                         | Depende de                     |
| ---------------- | ---------------------------------------------------------------------------------------------------- | ------------------------------ |
| `TerminalCore`   | Configuración (`AppConfig`, `ConfigStore`), snippets, búsqueda difusa, ranking de la paleta, comandos de la app (`AppCommand`), colores del tema, resultado y duración de los comandos | Solo Foundation |
| `TerminalPty`    | En C: crea el proceso del shell con `forkpty` y cambia el tamaño de la terminal                      | libc                           |
| `TerminalEngine` | El motor: arranca el shell con su integración, libghostty-vt interpreta la salida y `VTSurfaceView` la dibuja con CoreText y traduce teclado, ratón, selección, enlaces e IME | AppKit, CoreText, GhosttyVt, Pty, Core |
| `TerminalUI`     | Ventanas, pestañas, paneles divididos y la paleta de comandos                                        | AppKit, Core, Engine           |
| `TerminalH`      | El ejecutable: conecta las piezas y construye el menú a partir de `AppCommand`                       | Todos                          |

Solo `TerminalEngine` sabe que existe libghostty-vt: lo importa con `internal import` y el resto de la app solo ve `TerminalSurface`, que implementa `VTSurfaceView`. `make arch` comprueba que nadie rompa esta regla.

## Cómo fluye una acción

1. Pulsas ⌘D. El menú, construido desde `AppCommand.splitRight`, llama a `AppDelegate.perform(.splitRight)`.
2. `AppDelegate` busca la ventana activa (`WorkspaceWindowController`) y le pide `split(.right)`.
3. La ventana pide al motor una terminal nueva (`engine.makeSurface`) en el directorio del panel actual y la coloca con `PaneContainer`.

La paleta (⌘P) usa los mismos `AppCommand`, así que cualquier acción nueva aparece en el menú y en la paleta a la vez.

Las teclas con ⌘ no llegan al shell: la terminal las devuelve a AppKit, que las resuelve con el menú. Las acciones que actúan sobre una terminal (tamaño de letra, limpiar, bloques) viajan como `TerminalAction` hasta el panel activo, que las aplica en su `VTSurfaceView`.

## Archivos del usuario

En `~/.config/terminal-h/`:

| Archivo                  | Quién lo escribe                         |
| ------------------------ | ---------------------------------------- |
| `config.json`            | Tú. Se crea con valores por defecto si falta |
| `snippets.json`          | Tú. Se crea con dos ejemplos si falta    |

## Carpetas del repositorio

```
Sources/
  TerminalCore/   Config/ Snippets/ Search/ Commands/ Theme/ Blocks/
  TerminalPty/    terminal_pty.c  include/terminal_pty.h
  TerminalEngine/ TerminalSurface.swift  TerminalEngine.swift
                  Terminal/ (VTTerminal, VTFrame, VTBlockRecorder)  Shell/ (ShellLaunch, PseudoTerminal)
                  Input/ (VTEncoders, VTKeymap)  Rendering/ (VTFont, dibujo, VTBoxDrawing)
                  Surface/ (VTSurfaceView, teclado, ratón, bloques, VTLinkDetector)
  TerminalUI/     Theme/ Workspace/ Palette/
  TerminalH/      main.swift  AppDelegate.swift  MainMenu.swift  AppBundle.swift
Tests/            TerminalCoreTests/  TerminalEngineTests/
Resources/        Info.plist  snippets/default.json  terminfo/xterm-ghostty.terminfo  AppIcon.icns
scripts/          build-ghostty-vt.sh  gen-vt-keymap.py  build-app.sh  check-architecture.sh  make-icon.sh/.swift
vendor/           GhosttyVt.xcframework y shell-integration/ (no están en git; los crea `make engine`)
```
