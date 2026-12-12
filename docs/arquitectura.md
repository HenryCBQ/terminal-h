# Arquitectura

terminal-h es un paquete de SwiftPM con siete módulos. Cada uno solo conoce a los que están a su derecha o debajo:

```
TerminalH  ──▶  TerminalUI  ──▶  TerminalEngine  ──▶  TerminalPty    (C: forkpty)
(arranque)      (ventanas)  │    (el motor)       ├─▶  SystemProbe    (procesos, sin UI)
                            │                     └─▶  TerminalCore   (lógica pura)
                            └─▶  TerminalPanels  ──▶  TerminalCore
                                 (barra lateral)
```

## Módulos

| Módulo           | Qué contiene                                                                                         | Depende de                     |
| ---------------- | ---------------------------------------------------------------------------------------------------- | ------------------------------ |
| `TerminalCore`   | Configuración (`AppConfig`, `ConfigStore`), snippets, búsqueda difusa, ranking de la paleta, comandos de la app (`AppCommand`), colores del tema, resultado y duración de los comandos, el texto del aviso al cerrar | Solo Foundation |
| `TerminalPty`    | En C: crea el proceso del shell con `forkpty` y cambia el tamaño de la terminal                      | libc                           |
| `SystemProbe`    | Lee el sistema sin interfaz: nombre de un proceso y el programa que ocupa una terminal (`ProcessProbe`). Aquí llegarán CPU, memoria, disco y la lista de procesos | Darwin |
| `TerminalEngine` | El motor. `TerminalSession` es una terminal sin vista: shell, PTY, libghostty-vt, cola de lectura y escritura, bloques. `VTSurfaceView` es solo la vista: la dibuja con CoreText al ritmo de la pantalla y traduce teclado, ratón, selección, enlaces e IME | AppKit, CoreText, GhosttyVt, Pty, SystemProbe, Core |
| `TerminalPanels` | Vistas de la barra lateral (`SidebarViewController`). No conoce el motor: recibe lo que muestra ya resuelto | AppKit, Core |
| `TerminalUI`     | Ventanas, pestañas, paneles divididos, la barra lateral, el aviso al cerrar y la paleta de comandos  | AppKit, Core, Engine, Panels   |
| `TerminalH`      | El ejecutable: conecta las piezas y construye el menú a partir de `AppCommand`                       | Todos                          |

Solo `TerminalEngine` sabe que existe libghostty-vt: lo importa con `internal import` y el resto de la app solo ve `TerminalSurface`, que implementa `VTSurfaceView`. `TerminalSession` (carpeta `Session/`) no importa AppKit. `make arch` comprueba estas reglas.

## Paneles y barra lateral

Una ventana (`WorkspaceWindowController`) tiene un árbol de paneles (`PaneContainer`). Un panel es cualquier vista que cumpla `WorkspacePane`: título, carpeta, programa en marcha, foco y cerrar. Hoy el único es `TerminalPane`; el visor de archivos de la fase D será otro, y las divisiones, el foco y ⌘W funcionarán igual con él.

La barra lateral (⌘B) se crea la primera vez que la abres, para no gastar nada al arrancar. Muestra la carpeta y el programa del panel activo, y es donde irán el explorador y la salud del sistema.

## Una terminal por dentro

```
shell ⇄ PTY (no bloqueante) ⇄ cola de E/S ⇄ libghostty-vt ──▶ VTFrameReader ──▶ VTSurfaceView.draw
                 ▲ cola de escritura                     (al ritmo de la pantalla, CADisplayLink)
```

- **Lectura:** cada bloque que llega del shell se pasa a libghostty-vt en una cola propia y se pide un fotograma. El fotograma se lee en el siguiente refresco de la pantalla, solo con las filas que cambiaron.
- **Escritura:** teclas, pegados y respuestas del motor van a una cola. Si el programa no lee, los bytes esperan ahí; ni el hilo principal ni la cola de lectura se quedan esperando nunca.
- **Salida sincronizada** (modo 2026, la usa Claude Code): mientras el programa la pide no se dibuja, con un máximo de un segundo, para no mostrar pantallas a medio escribir.
- **Al cerrar** se manda `SIGHUP` al shell y se recoge el proceso; si no termina en dos segundos, `SIGKILL`.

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
  TerminalCore/   Config/ Snippets/ Search/ Commands/ Theme/ Blocks/ Workspace/
  TerminalPty/    terminal_pty.c  include/terminal_pty.h
  SystemProbe/    ProcessProbe.swift
  TerminalEngine/ TerminalSurface.swift  TerminalEngine.swift
                  Session/ (TerminalSession)  Terminal/ (VTTerminal, VTFrame, VTBlockRecorder)
                  Shell/ (ShellLaunch, PseudoTerminal)  Input/ (VTEncoders, VTKeymap)
                  Rendering/ (VTFont, dibujo, VTBoxDrawing)
                  Surface/ (VTSurfaceView, teclado, ratón, bloques, VTLinkDetector, VTLinkPolicy, VTCursorMotion)
  TerminalPanels/ Sidebar/
  TerminalUI/     Theme/ Workspace/ (WorkspacePane, TerminalPane, PaneContainer, CloseConfirmation) Palette/
  TerminalH/      main.swift  AppDelegate.swift  MainMenu.swift  AppBundle.swift
Tests/            TerminalCoreTests/  SystemProbeTests/  TerminalEngineTests/
Resources/        Info.plist  snippets/default.json  terminfo/xterm-ghostty.terminfo  AppIcon.icns
scripts/          build-ghostty-vt.sh  gen-vt-keymap.py  build-app.sh  bench.sh  check-architecture.sh  make-icon.sh/.swift
vendor/           GhosttyVt.xcframework y shell-integration/ (no están en git; los crea `make engine`)
```
