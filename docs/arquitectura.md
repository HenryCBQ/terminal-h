# Arquitectura

terminal-h es un paquete de SwiftPM con diez módulos. Cada uno solo conoce a los que están a su derecha o debajo:

```
TerminalH  ──▶  TerminalUI  ──▶  TerminalEngine   ──▶  TerminalPty    (C: forkpty)
(arranque)      (ventanas)  │    (el motor)        ├─▶  SystemProbe    (sistema, sin UI)
                            │                      └─▶  TerminalCore   (lógica pura)
                            ├─▶  TerminalPanels   ──▶  SystemProbe, TerminalCore
                            │    (barra lateral)
                            └─▶  TerminalViewers  ──▶  DataFormats (XLSX), TerminalCore
                                 (visor de archivos)
```

El motor, los paneles, los visores y las ventanas comparten además `InterfaceKit`, que solo conoce a `TerminalCore`.

## Módulos

| Módulo            | Qué contiene                                                                                         | Depende de                     |
| ----------------- | ---------------------------------------------------------------------------------------------------- | ------------------------------ |
| `TerminalCore`    | Configuración, snippets, búsqueda difusa, comandos de la app (`AppCommand`), temas, resultado de los comandos, textos de los avisos, etiquetas de pestaña, rama de git (`GitHead`), resaltado de sintaxis (`Highlight/`), formatos (`Formats/`: JSON, enlaces Markdown, codificación de texto, líneas, cambios en disco y qué cargar de un archivo), CSV y el modelo de tabla (`Tabular/`), historial del shell (`History/`), completado, historial y entrecomillado del editor (`Input/`), el prompt con sus colores (`Shell/`) la app a la que pertenece un proceso (`Processes/`) y las esperas y cancelaciones (`Concurrency/`) | Solo Foundation |
| `TerminalPty`     | En C: crea el proceso del shell con `forkpty` y cambia el tamaño de la terminal                      | libc                           |
| `SystemProbe`     | Lee el sistema sin interfaz: CPU, GPU, memoria, discos, red, batería, datos del Mac, procesos, sus puertos TCP en escucha y UDP abiertos (libproc) y su tráfico (`nettop`), apps instaladas y Homebrew, el listado y el peso de carpetas (`Files/`), el estado de git (`git status`) y comandos con tiempo límite (`BoundedCommand`) | Darwin, IOKit |
| `DataFormats`     | ZIP y XLSX (con `Compression` de Apple): lectura, y al guardar reescribe solo las hojas editadas                                                 | Foundation, Compression        |
| `InterfaceKit`    | Ayudas de AppKit que usan varios módulos: colores, símbolos, fuentes, menús, teclas, tablas, avisos, portapapeles y el resaltado de la selección. No contiene comportamiento de la app | AppKit, Core |
| `TerminalEngine`  | El motor. `TerminalSession` es una terminal sin vista: shell, PTY, libghostty-vt, cola de lectura y escritura, bloques. `VTSurfaceView` es solo la vista: la dibuja con CoreText al ritmo de la pantalla y traduce teclado, ratón, selección, enlaces, rutas, búsqueda e IME | AppKit, CoreText, GhosttyVt, Pty, SystemProbe, InterfaceKit, Core |
| `TerminalPanels`  | La barra lateral: explorador, salud del sistema, procesos y apps. No conoce el motor: recibe lo que muestra ya resuelto | AppKit, InterfaceKit, Core, SystemProbe |
| `TerminalViewers` | El visor de archivos (`FileViewerController`): código, JSON, Markdown, CSV y XLSX; y a dónde va lo que no se muestra (`FileRoute`) | AppKit, InterfaceKit, Core, DataFormats |
| `TerminalUI`      | Ventanas, pestañas propias, barra de estado, paneles divididos, editor de comandos, barra de búsqueda, el aviso al cerrar y la paleta | AppKit, InterfaceKit, Core, Engine, Panels, Viewers, SystemProbe |
| `TerminalH`       | El ejecutable: conecta las piezas, construye el menú a partir de `AppCommand` y abre los archivos de `th` | Todos                          |

Solo `TerminalEngine` sabe que existe libghostty-vt: lo importa con `internal import` y el resto de la app solo ve `TerminalSurface`, un protocolo que implementa `VTSurfaceView`. `TerminalSession` (carpeta `Session/`) no importa AppKit. Ni los paneles ni los visores ven el motor. `make arch` comprueba estas reglas, y que ningún archivo pase de 500 líneas.

## Paneles y barra lateral

Una ventana (`WorkspaceWindowController`) tiene sus propias pestañas (`WorkspaceTab`, dibujadas por `TabBarView`; no usa las pestañas nativas de macOS). Cada pestaña tiene un árbol de paneles (`PaneContainer`). Un panel es cualquier vista que cumpla `WorkspacePane`: título, carpeta, programa en marcha, estado del shell, foco, cerrar y tema. Hay dos: `TerminalPane` (la terminal, su editor de comandos y su barra de búsqueda) y `FileViewerPane` (envuelve el visor). Un archivo sin editar es provisional (`FileViewerPane.isPreview`): el siguiente que se abre ocupa su pestaña, salvo que se pida aparte (`inNewTab`). Las divisiones (⌘D) son para terminales. `GitBranchMonitor` vigila la carpeta de git de cada panel y avisa cuando cambia la rama. El foco y ⌘W funcionan igual con los dos.

Con un visor activo, ⌘+ y ⌘- hacen zoom del archivo (`FileViewerController.zoom`, con un único control en la cabecera para todos los tipos). Si no, cambian `AppTheme.scale`, que siguen las terminales (vía `TerminalEngine.apply`), el editor, las pestañas, la barra de estado y la barra lateral (`SidebarViewController.apply(scale:)`).

El motor avisa del estado del shell con `ShellActivity` (en el prompt, qué corre, cómo terminó el último comando), sacado de las marcas OSC 133. De ahí salen el icono y el punto de cada pestaña, la barra de estado y cuándo se muestra el editor de comandos.

La barra lateral (⌘B) se crea la primera vez que la abres, para no gastar nada al arrancar, y deja de medir en cuanto se cierra.

## El editor de comandos

`CommandInputView` es un `NSTextView` debajo de la terminal que solo aparece cuando el shell espera un comando. Al pulsar ↵ llama a `TerminalSurface.execute`: borra lo que hubiera en la línea del shell (⌃E ⌃U), teclea el comando y un retorno de carro en una sola escritura. Solo los comandos de varias líneas o con caracteres de control van como pegado, con el retorno 50 ms después. El shell lo ejecuta y lo guarda en su historial como siempre. Mientras el editor está activo, la terminal oculta su cursor y un clic en ella devuelve el foco al editor. Mientras corre un programa se oculta, tras 150 ms para no parpadear con los comandos rápidos; en esos 150 ms ya se ve atenuado y las teclas van al programa, no al editor.

### El prompt encima del editor

Con `inputEditor` y `shellIntegration` activos, cada sesión de zsh arranca con `ZDOTDIR` en `Resources/shell/zsh`, que carga la integración de Ghostty y después `terminal-h.zsh`. Ese script, en cada `precmd`, expande el prompt del usuario con `print -P`, lo escribe en un archivo temporal de la sesión (`$TMPDIR/terminal-h-prompts/`) y deja como `PS1` solo `❯ `. En bash (de Homebrew, 4.4 o más nuevo) lo hace `shell/bash/terminal-h.bash`, cargado por `ENV` después de la integración de Ghostty, envolviendo su `__ghostty_precmd`; en fish, `shell/fish/vendor_conf.d/00-terminal-h.fish`, que entra por `XDG_DATA_DIRS` antes que el de Ghostty. Cuando la terminal vuelve al prompt (OSC 133), `TerminalPane` lee ese archivo, `PromptText` (en `TerminalCore`) convierte sus colores ANSI en tramos y el editor los muestra en una línea encima.

## Temas

`ThemePalette.all` tiene los cinco temas. `AppTheme.apply` cambia el tema de la app y avisa con una notificación; cada ventana, panel, visor y la barra lateral se vuelven a pintar, y el motor recibe la paleta nueva (`TerminalEngine.apply(palette:)`).

## Una terminal por dentro

```
shell ⇄ PTY (no bloqueante) ⇄ cola de E/S ⇄ libghostty-vt ──▶ VTFrameReader ──▶ VTSurfaceView.draw
                 ▲ cola de escritura                     (al ritmo de la pantalla, CADisplayLink)
```

- **Lectura:** cada bloque que llega del shell se pasa a libghostty-vt en una cola propia y se pide un fotograma. El fotograma se lee en el siguiente refresco de la pantalla, solo con las filas que cambiaron.
- **Escritura:** teclas, pegados y respuestas del motor van a una cola. Si el programa no lee, los bytes esperan ahí; ni el hilo principal ni la cola de lectura se quedan esperando nunca.
- **Salida sincronizada** (modo 2026, la usa Claude Code): mientras el programa la pide no se dibuja, con un máximo de un segundo desde el primer fotograma saltado, para no mostrar pantallas a medio escribir.
- **Al cerrar** se manda `SIGHUP` al shell y se recoge el proceso; si no termina en dos segundos, `SIGKILL`.

## Cómo fluye una acción

1. Pulsas ⌘D. El menú, construido desde `AppCommand.splitRight`, llama a `AppDelegate.perform(.splitRight)`.
2. `AppDelegate` busca la ventana activa (`WorkspaceWindowController`) y le pide `split(.right)`.
3. La ventana pide al motor una terminal nueva (`engine.makeSurface`) en el directorio del panel actual y la coloca con `PaneContainer`.

La paleta (⌘P) usa los mismos `AppCommand`, así que cualquier acción nueva aparece en el menú y en la paleta a la vez.

Las teclas con ⌘ no llegan al shell: la terminal las devuelve a AppKit, que las resuelve con el menú. Las acciones que actúan sobre una terminal (limpiar, copiar, pegar, bloques) viajan como `TerminalAction` hasta el panel activo, que las aplica en su `VTSurfaceView`.

## Archivos del usuario

En `~/.config/terminal-h/`:

| Archivo                  | Quién lo escribe                         |
| ------------------------ | ---------------------------------------- |
| `config.json`            | Tú. Se crea con valores por defecto si falta |
| `snippets.json`          | Tú. Se crea con dos ejemplos si falta    |

## Carpetas del repositorio

```
Sources/
  TerminalCore/   Config/ Snippets/ Search/ Commands/ Theme/ Blocks/ Workspace/ Shell/ (PromptText)
                  Highlight/ Formats/ (JSON, enlaces Markdown, codificación de texto, líneas, sellos de archivo)
                  Tabular/ History/ Input/ Processes/ (AppBundle) Concurrency/
  DataFormats/    ZipArchive, ZipWriter, XLSXWorkbook, XLSXEditor
  TerminalPty/    terminal_pty.c  include/terminal_pty.h
  SystemProbe/    Files/ (listado y peso de carpetas), estado de git, procesos, puertos, tráfico, CPU, GPU, memoria, discos, red, batería, apps, Homebrew
  InterfaceKit/   un archivo por tema (Colors, Images, Menus, Tables, Alerts…)
  TerminalEngine/ TerminalSurface.swift  TerminalEngine.swift
                  Session/ (TerminalSession)  Terminal/ (VTTerminal, VTFrame, VTBlockRecorder, VTSearch)
                  Shell/ (ShellLaunch, PseudoTerminal)  Input/ (VTEncoders, VTKeymap)
                  Rendering/ (VTFont, dibujo, VTBoxDrawing, VTGlyphCache)
                  Surface/ (VTSurfaceView, VTFrameScheduler, teclado, ratón, pegado, bloques, búsqueda, barra de desplazamiento,
                            VTLinkDetector, VTPathDetector, VTLinkPolicy, VTCursorMotion)
  TerminalPanels/ Sidebar/ y una carpeta por sección
  TerminalViewers/ FileViewerController, Content/ (un visor por tipo) Code/ Markdown/ Table/ Chrome/ Model/
  TerminalUI/     Theme/ Chrome/ (pestañas, barra de estado, búsqueda) Input/ (editor de comandos)
                  Workspace/ (ventana, SidebarHost, TabCollection, WorkspaceTab, WorkspacePane, TerminalPane, FileViewerPane, PaneContainer) Palette/
  TerminalH/      main.swift  AppDelegate.swift  MainMenu.swift  AppBundle.swift
Tests/            TerminalCoreTests/  SystemProbeTests/  DataFormatsTests/  TerminalEngineTests/
                  TerminalPanelsTests/  TerminalViewersTests/  TerminalUITests/
Resources/        Info.plist  snippets/default.json  terminfo/xterm-ghostty.terminfo  shell/{zsh,bash,fish}/ (prompt encima del editor)  AppIcon.icns
scripts/          build-ghostty-vt.sh  gen-vt-keymap.py  build-app.sh  bench.sh  check-architecture.sh  make-icon.sh/.swift
                  make-signing-cert.sh  make-dmg.sh  release.sh  clean.sh
get.sh            instalador de un comando: descarga la última versión publicada
install.sh        instalador desde el código
vendor/           GhosttyVt.xcframework y shell-integration/ (no están en git; los crea `make engine`)
```
