# Plan por fases

Auditoría del 12 de diciembre de 2026 sobre el commit `ba323ca` (bloques de comandos), y el plan que sale de ella. La tabla corta de estado sigue en [README.md](README.md) § Hoja de ruta; este documento explica el porqué y el orden.

## Resumen

La base es buena: módulos limpios, motor rápido (libghostty-vt), app de 3 MB, 50 pruebas en verde y `make verify` pasando. Pero la auditoría encontró **un bug que explica el problema del `cat`**, dos bugs serios del PTY y varios huecos de rendimiento. Y para construir lo que falta (visores, paneles, monitor) hace falta antes un pequeño cambio de arquitectura: hoy todo vive dentro de `VTSurfaceView`.

Orden propuesto:

| Fase | Qué | Tamaño | Se nota |
| --- | --- | --- | --- |
| **A** | Arreglos: historial, PTY, recarga de config, parpadeo en Claude Code | S | Sí: el `cat` largo |
| **B** | Arquitectura: sesión separada de la vista, paneles genéricos, barra lateral | M | No (habilita C–E) |
| **C** | Identidad visual y búsqueda: temas, barra de pestañas, barra de estado, ⌘F | M | Mucho |
| **D** | Visor de archivos: código con colores, JSON, config, Markdown, CSV, XLSX | L | Mucho |
| **E** | Barra lateral: explorador, salud del sistema, procesos, apps | L | Mucho |
| **F** | Editor de la línea de comandos e historial | L | Mucho |
| **G** | Perfiles de IA, notificaciones, restaurar sesión, render en Metal si hace falta | M | Sí |

A va primero porque es pequeña y arregla lo que ya molesta. B va antes que D y E porque sin ella cada panel nuevo engorda `VTSurfaceView`. El editor de línea (F) pasa detrás de los visores: es el cambio más arriesgado (intercepta el editor del shell) y lo pedido ahora es ver archivos y el sistema. Si prefieres el editor antes, C, D y E no dependen de él.

## Resultado de las fases A y B (12 de diciembre de 2026)

Arreglados los hallazgos 1 a 12 y el 14, cada uno con su prueba. El 13 (`th archivo`) se arregló después, en la fase D.

| Medida (mediana de 5, intercalando versiones en el mismo Mac) | Antes | Después |
| --- | --- | --- |
| Arranque hasta el shell | 146–149 ms | 148 ms |
| Memoria en reposo | 80 MB | 81 MB |
| Memoria máxima tras `cat` de 25 MB | 87 MB | 137 MB |
| `cat` de 25 MB | 0,14 s | 0,15 s |
| App | 3,1 MB | 3,2 MB |

El pico de memoria sube porque ahora el historial sí se guarda: antes se tiraba casi todo (bug 1). El `cat` sale 10 ms más lento de forma constante y la causa no está aislada: con `"scrollback": 10000` no baja, así que no es el tamaño del historial. Queda pendiente mirarlo con los signposts `frame` y `draw` en Instruments.

Diferencias con lo planeado:

- `DataFormats`, `TerminalViewers`, `Highlight/` y `Tabular/` se crean en la fase D, con su primer contenido real; un módulo vacío no aporta nada.
- `SystemProbe` empieza solo con procesos (lo necesita el aviso al cerrar); CPU, memoria, disco y red llegan en la fase E.
- La barra lateral (⌘B) ya existe, plegada y creada solo al abrirla. Muestra la carpeta y el programa del panel activo, y anuncia lo que vendrá.

## Resultado de las fases C a F (12 de diciembre de 2026)

Cómo se usa todo lo nuevo: [uso.md](uso.md).

- **C:** cinco temas (Medianoche, Grafito, Océano, Brasa y Papel, claro) con vista previa en la paleta; pestañas propias con icono del programa y punto de estado; barra de estado con carpeta, rama de git y resultado del último comando; ⌘F con la búsqueda de libghostty-vt; más margen alrededor del texto. La barra de desplazamiento se ensancha al acercar el ratón y se arrastra; un clic en el carril salta a ese punto.
- **D:** visor nativo para código, JSON (valida y formatea), Markdown, CSV editable y XLSX (las imágenes y los PDF, que al principio también tenían visor, se abren ahora con su app de macOS). Se abre con ⌘clic en una ruta (`archivo:42` salta a la línea), `th archivo`, ⌘O o el explorador. Cada archivo se abre en su propia pestaña.
- **E:** barra lateral con explorador (sigue al `cd`), sistema (CPU por núcleo, memoria, discos, red, batería), procesos (filtro, «En tus terminales», terminar con confirmación) y apps con Homebrew. Solo mide con la sección a la vista.
- **F:** editor de comandos nativo con colores, sugerencia del historial, ⇥ para completar, ⌃R para buscar en el historial y varias líneas.

Medido con `make bench`, versión anterior y nueva seguidas en la misma máquina: arranque 138 → 155 ms, memoria en reposo 80 → 85 MB, pico 137 → 146 MB, `cat` de 25 MB 0,15 s en las dos. La app pasa de 3,2 a 4,5 MB.

Lo que se quedó fuera o cambió respecto al plan:

- **Sin ligaduras.** Piden dar forma al texto por tramos y cuestan en cada fotograma; quedan para cuando `make bench` diga que caben.
- **La búsqueda ignora mayúsculas solo en letras sin tilde** (es lo que ofrece libghostty-vt).
- **El editor de comandos necesita la integración de shell.** Sin ella (`ssh` a otra máquina, otro shell) la terminal funciona como antes.
- **No se hicieron:** relleno y espaciado configurables, el JSON plegable por nodos, la temperatura en el panel de sistema y el mapeo en memoria de archivos grandes (se leen por partes). La barra de estado es una por ventana, no por panel, y el Markdown usa un renderizador propio en lugar de `AttributedString(markdown:)`.

## Auditoría del 13 de diciembre de 2026

Una revisión completa (motor, interfaz, visores, paneles y sondas) encontró unos 60 problemas; están todos arreglados, cada uno con su prueba cuando no necesita una ventana. Los que más se notan:

- **Seguridad:** un programa ya no puede leer tu portapapeles (OSC 52); el shell no hereda descriptores de la app; un nombre de carpeta con salto de línea no puede colar un comando; «Terminar proceso» comprueba que el PID sigue siendo el mismo proceso; pegar varias líneas sin pegado protegido pregunta antes; un XLSX, ZIP o imagen preparados no pueden agotar la memoria; el visor nunca ejecuta un archivo; los snippets entrecomillan lo que escribes.
- **Datos:** ⌘S ya no puede truncar un archivo que creció; `config.json` no se reemplaza si no se puede leer; los guardados son atómicos y no cambian la codificación sin preguntar; Esc en el editor se puede deshacer.
- **Rapidez:** cargas, recargas, Markdown, listados de carpetas, rama de git y completado fuera del hilo principal; pestañas en segundo plano y paneles tapados dejan de trabajar; caché de glifos; historial y búsqueda difusa más rápidos.
- **Pendientes que se resolvieron a la vez:** certificado de firma propio, enlaces entre archivos Markdown, prompt encima del editor en bash y fish, puertos UDP, estado de git en el explorador y edición de XLSX.

Se mantiene a propósito un detalle: al ocultarse el editor, la terminal cambia de tamaño y un programa a pantalla completa recibe un aviso de redimensión justo al arrancar ([decisions.md](../.agents/decisions.md)).

## Hallazgos

Estado: los 14 están arreglados (1 a 12 y 14 en las fases A y B, 13 en la D). Las tablas describen el código del commit `ba323ca`; los números de línea son de entonces.

### Bugs confirmados con pruebas

| # | Bug | Evidencia | Gravedad |
| --- | --- | --- | --- |
| 1 | **El historial guarda ~10 veces menos de lo configurado.** libghostty-vt tiene dos límites, por líneas y por bytes; solo fijamos el de líneas y el de bytes queda en su valor por defecto (10.000 bytes, redondeado a una página de ~400 KB). Por eso tras un `cat` largo solo puedes subir unas pocas pantallas. | Con `scrollback: 10000` y 20.000 líneas: se guardan **1.057** a 80 columnas y **333** a 160. Fijando también `GHOSTTY_TERMINAL_OPT_SCROLLBACK_MAX_BYTES`: **9.937** y **9.869**. [VTTerminal.swift:157](../Sources/TerminalEngine/Terminal/VTTerminal.swift) | Alta |
| 2 | **Cada pestaña o panel cerrado deja un proceso zombi.** `PseudoTerminal.close()` manda `SIGHUP` y cancela la fuente de salida del proceso antes de que muera, así que nadie llama a `waitpid`. | El shell queda en estado `Z` tras cerrar. Se acumulan hasta salir de la app. [PseudoTerminal.swift:96](../Sources/TerminalEngine/Shell/PseudoTerminal.swift) | Media |
| 3 | **Pegar mucho texto puede congelar la app.** Las escrituras al PTY son bloqueantes y se hacen en el hilo principal. Si el programa no lee (o lee despacio) con la terminal en modo raw, como zsh, vim o Claude Code mientras editan, el hilo principal se queda esperando. | Escribir 64 KB a un proceso en modo raw que no lee sigue bloqueado pasado 1,5 s. [PseudoTerminal.swift:73](../Sources/TerminalEngine/Shell/PseudoTerminal.swift) | Alta |

### Bugs por lectura de código

| # | Bug | Dónde |
| --- | --- | --- |
| 4 | **Riesgo de bloqueo total.** Las respuestas del motor al shell (`onWritePty`, por ejemplo a consultas de cursor o de color) se escriben en el PTY **con el candado de la terminal tomado** y en la misma cola que lee. Si el shell no lee porque está esperando a que leamos, nadie avanza, y el hilo principal se queda esperando el candado en el siguiente redibujo. Lo arregla la misma cola de escritura que el bug 3. | [VTTerminal.swift:183](../Sources/TerminalEngine/Terminal/VTTerminal.swift), [VTSurfaceView.swift:331](../Sources/TerminalEngine/Surface/VTSurfaceView.swift) |
| 5 | **⇧⌘R no aplica casi nada.** `apply(_:)` solo cambia el tamaño de letra; `scrollback`, `cursorStyle` y `cursorBlink` no llegan a las terminales abiertas. | [VTSurfaceView.swift:147](../Sources/TerminalEngine/Surface/VTSurfaceView.swift) |
| 6 | **Parpadeo en Claude Code y TUIs modernas.** No usamos la «salida sincronizada» (modo 2026, `GHOSTTY_TERMINAL_OPT_RENDER_HOLD`): dibujamos fotogramas a medio escribir. | No implementado |
| 7 | **El redibujo no va al ritmo de la pantalla.** Cada bloque leído del PTY encola un refresco en el hilo principal; no hay `CADisplayLink`. Con salida masiva compite por el candado y redibuja de más. | [VTSurfaceView.swift:183](../Sources/TerminalEngine/Surface/VTSurfaceView.swift) |
| 8 | **Caché de colores sin límite.** Un color por cada RGB distinto que aparezca; con degradados de 24 bits (lolcat, imágenes en ANSI) crece sin fin. | [VTSurfaceView+Drawing.swift:60](../Sources/TerminalEngine/Rendering/VTSurfaceView+Drawing.swift) |
| 9 | **Los bloques invalidan toda la vista.** Mientras un comando escribe, el último bloque cambia de tamaño en cada refresco y eso marca la vista entera para redibujar, aunque solo cambie una fila. | [VTSurfaceView+Blocks.swift:31](../Sources/TerminalEngine/Surface/VTSurfaceView+Blocks.swift) |
| 10 | **⌘clic abre cualquier esquema de URL**, incluido `file://` a una app. Un enlace OSC 8 puede mostrar un texto y apuntar a otra cosa. Conviene limitarlo a `http`, `https` y `mailto`, mostrar el destino al pasar el ratón y revelar en Finder los `file://`. | [VTSurfaceView+Mouse.swift:84](../Sources/TerminalEngine/Surface/VTSurfaceView+Mouse.swift) |
| 11 | **Clic para mover el cursor falla con emoji o CJK.** Cuenta celdas, pero cada flecha mueve un carácter, y un carácter ancho ocupa dos celdas. | [VTSurfaceView+Mouse.swift:111](../Sources/TerminalEngine/Surface/VTSurfaceView+Mouse.swift) |
| 12 | **Cerrar una pestaña con algo corriendo no avisa.** Un `⌘W` mata una compilación o una sesión de Claude Code sin preguntar. | [WorkspaceWindowController.swift:57](../Sources/TerminalUI/Workspace/WorkspaceWindowController.swift) |
| 13 | **`th` no hace nada con argumentos.** `install.sh` crea `th` como `open -a terminal-h "$@"`, pero la app no implementa `application(_:openFiles:)`. Es justo la puerta natural para `th archivo.csv`. | [install.sh](../install.sh), [AppDelegate.swift](../Sources/TerminalH/AppDelegate.swift) |
| 14 | Al cambiar la fuente sin que cambie el número de filas y columnas, el tamaño en píxeles que se informa al shell queda viejo (lo usan las imágenes). Menor. | [VTSurfaceView.swift:289](../Sources/TerminalEngine/Surface/VTSurfaceView.swift) |

### Rendimiento

- **Lo que ya va bien:** el motor procesa ~120 MB/s, la app arranca el shell en 114 ms y pesa 3 MB. Leer un fotograma completo de 200 × 60 cuesta ~3,9 ms en *debug* (bastante menos en *release*).
- **Dónde se va el tiempo:** el dibujo es CoreText en CPU sobre la capa de la vista. Cuando la salida hace scroll, todas las filas quedan sucias y se redibuja la pantalla entera, celda por celda. En una ventana grande a 120 Hz eso es el cuello de botella probable, pero **no está medido**.
- **Antes de optimizar, medir.** La Fase A añade `make bench`, que automatiza el procedimiento de [motor-terminal.md](motor-terminal.md) § Cómo medir, y marcas `os_signpost` en leer y dibujar, para comparar cada cambio. Solo si las medidas lo piden se pasa el dibujo a Metal con un atlas de glifos (Fase G).

### Arquitectura (antes de la fase B; ya resuelto)

- **`VTSurfaceView` hace de todo** (~1.400 líneas en cinco archivos): el PTY, el motor, la cola de E/S, el dibujo, el teclado, el ratón, la selección y los bloques. Los paneles que vienen (procesos, monitor, visor) necesitan saber cosas de una sesión (proceso en primer plano, directorio, último comando) sin pasar por una vista.
- **El espacio de trabajo solo sabe de terminales.** `PaneContainer` y `TerminalPane` no admiten otro tipo de panel, así que un visor de CSV no puede ir en una división al lado de una terminal.
- **No hay sitio para una barra lateral.** La ventana es solo el árbol de paneles.
- **No sabemos qué proceso corre en cada terminal.** Hace falta para avisar al cerrar, para títulos útiles, para detectar Claude Code y para el panel de procesos. Se obtiene con `tcgetpgrp` sobre el PTY y `proc_pidinfo`.

## Fase A — Arreglos y medición (hecha)

Objetivo: que lo que ya existe funcione bien, y tener números para comparar.

1. **Historial:** fijar también el límite de bytes. Subir el valor por defecto a **50.000 líneas**, con un tope de bytes por terminal (por ejemplo 128 MB) para que una pestaña con `yes` no se coma la memoria. La memoria solo se usa si el historial se llena. Corregir [configuracion.md](configuracion.md).
2. **PTY:** descriptor no bloqueante, cola de escritura con `DispatchSourceWrite` (ni el hilo principal ni el candado esperan nunca al shell), y `waitpid` al cerrar.
3. **Recarga de config:** que ⇧⌘R aplique historial, cursor y parpadeo a las terminales abiertas.
4. **Salida sincronizada** (modo 2026) y **redibujo al ritmo de la pantalla** con `CADisplayLink`.
5. **Caché de colores con tope**, invalidación por filas también en los bloques.
6. **Enlaces seguros** y **clic para mover** con caracteres anchos.
7. **Avisar al cerrar** una pestaña, panel o ventana con un proceso en primer plano que no sea el shell.
8. **`make bench`** y marcas `os_signpost`.

Cada arreglo lleva su prueba (los tres confirmados ya tienen una receta en este documento).

## Fase B — Arquitectura para crecer (hecha)

Objetivo: que cada función nueva sea un archivo o un módulo nuevo, no más código en la vista.

1. **`TerminalSession`** (en `TerminalEngine`, sin AppKit): PTY, motor, cola de E/S, bloques, proceso en primer plano y directorio. `VTSurfaceView` pasa a ser solo vista: dibuja y traduce eventos.
2. **Paneles genéricos:** `TerminalPane` se convierte en un caso de un protocolo `WorkspacePane` (terminal, visor de archivo, más adelante otros). Las divisiones, el foco y ⌘W funcionan igual para todos.
3. **Barra lateral:** la ventana pasa a `NSSplitViewController` con una barra lateral plegable (⌘B) y el árbol de paneles a la derecha.
4. **Módulos nuevos**, con sus reglas en `make arch`. Los marcados con † llegan en la fase D:

```
TerminalCore    + Highlight/ † (resaltado de sintaxis), Tabular/ † (CSV)   Solo Foundation
DataFormats †   XLSX (zip + XML con Compression de Apple)                 Foundation
SystemProbe     Procesos; CPU, memoria, disco, red y batería en la E      Darwin, sin AppKit
TerminalViewers † Visor de código, tabla y Markdown                       AppKit, Core, DataFormats
TerminalPanels  Barra lateral; explorador, monitor, procesos, apps        AppKit, Core, SystemProbe
```

Ni los visores ni los paneles importan `TerminalEngine`: hablan con la terminal a través de `TerminalUI`, como la paleta.

## Fase C — Identidad visual y búsqueda (hecha)

Objetivo: que deje de parecer el Terminal de macOS.

- **Temas:** varios incluidos (oscuro actual, uno claro y dos o tres más), elegibles en `config.json` y en la paleta, con vista previa al pasar por ellos.
- **Barra de pestañas propia** en lugar de las pestañas nativas: icono del proceso (zsh, Claude, vim, node), carpeta, indicador de «terminó con error» o «sigue corriendo», y reordenar arrastrando.
- **Barra de estado por panel** (opcional): carpeta, rama de git, duración y resultado del último comando.
- **Fuente por defecto con más carácter** y ligaduras opcionales (hoy las celdas se dibujan glifo a glifo; las ligaduras piden dar forma por tramos, y conviene medirlas con `make bench`).
- **⌘F: buscar en la salida y el historial** con la API de búsqueda de libghostty-vt (`search.h`), resaltando coincidencias y saltando entre ellas.
- Relleno y espaciado configurables y un poco más generosos.

## Fase D — Visor de archivos (hecha)

Objetivo: ver con formato cualquier archivo sin salir de la app. La terminal no puede dar color a `cat`: `cat` escupe bytes y no sabe qué tipo de archivo es. Hay dos caminos y conviene hacer los dos:

- **En la terminal, ya:** snippets en la paleta y una nota en la documentación para usar [`bat`](https://github.com/sharkdp/bat) (como `cat` con colores) y `delta` (diffs de git con colores). Cero código.
- **Visor nativo**, como un panel más que se puede poner al lado de la terminal:

| Formato | Qué muestra | Cómo |
| --- | --- | --- |
| Código (Swift, JS/TS, Python, Go, Rust, shell, C…) | Colores de sintaxis, números de línea, buscar | Resaltador propio en `TerminalCore/Highlight`, sin dependencias. Si se queda corto, tree-sitter (C, MIT) como decisión aparte |
| JSON | Bonito e indentado, plegable por nodos, ruta del nodo al hacer clic | Parser propio en streaming para archivos grandes |
| YAML, TOML, INI, `.env`, `.plist` | Colores y validación con el error en su línea | Resaltador + validadores ligeros |
| Markdown | Renderizado: títulos, listas, tablas, código con colores | `AttributedString(markdown:)` de Foundation (ya entiende la estructura y las tablas) pintado en `NSTextView`, sin web view |
| CSV / TSV | Tabla con cabecera fija, ordenar, filtrar, **editar y guardar** | `NSTableView` virtualizada; índice de desplazamientos por línea para archivos de millones de filas |
| XLSX | Hojas, celdas con formato básico; primero lectura, luego edición | Lector propio de zip + XML (`DataFormats`), sin Rust |
| Imágenes, PDF | Se abren con su app de macOS; Vista Rápida en el explorador | `NSWorkspace`, QuickLookUI |

**Cómo se abre:** ⌘clic sobre una ruta en la salida (también `archivo.swift:42`, que salta a esa línea), desde el explorador de la Fase E, o con `th archivo.csv` (arregla el bug 13).

Reglas: los archivos grandes se abren por partes (mapeo en memoria y resaltado solo de lo visible); nada se guarda sin ⌘S; no se reescribe un archivo que cambió en disco sin avisar.

## Fase E — Barra lateral: archivos y sistema (hecha)

| Panel | Qué hace | Coste en reposo |
| --- | --- | --- |
| **Explorador** | Árbol de la carpeta de la terminal activa (sigue al `cd`), iconos, estado de git, abrir en el visor, arrastrar rutas a la terminal | FSEvents solo de la carpeta visible |
| **Salud del sistema** | CPU por núcleo, memoria y presión, disco, red, batería y temperatura cuando la haya, con gráficas cortas | Muestrea solo con el panel visible, 1 vez por segundo |
| **Procesos** | Lista ordenable por CPU y memoria, árbol, filtro, los procesos de cada pestaña marcados, puertos en uso, terminar con confirmación | `libproc`, sin `ps` |
| **Apps instaladas** | `/Applications`, `~/Applications`, Homebrew (fórmulas y casks), tamaño y versión | Se calcula al abrir el panel |

Todo nativo con `NSOutlineView` y `NSTableView`, sin SwiftUI ni web view, según [decisions.md](../.agents/decisions.md). Matar un proceso siempre pide confirmación.

## Fase F — Editor de la línea de comandos (hecha)

Lo ya acordado: selección con ratón y ⇧, ⌥← →, ⌘Z, varias líneas y colores en la línea del prompt, más historial con búsqueda (lista de comandos anteriores con su resultado, tomada de los bloques). Va detrás de D y E por riesgo, no por importancia; se puede adelantar.

## Fase G — Perfiles, IA y pulido

- **Perfiles** para Claude Code, opencode y Antigravity: abrir una pestaña ya en el proyecto, con su tema e icono.
- **Notificaciones** del sistema cuando un programa las pide (OSC 9 y 777, las usa Claude Code) y **progreso** en la pestaña y el Dock (OSC 9;4). El motor ya las entrega; falta conectarlas.
- **Restaurar la sesión** al reabrir (pestañas, divisiones, carpetas e historial) con la API de instantáneas de libghostty-vt (`snapshot.h`).
- **Imágenes del protocolo de Kitty**.
- **Render en Metal** solo si `make bench` muestra que CoreText no aguanta ventanas grandes a 120 Hz.

## Cómo se verifica cada fase

- `make verify` en verde y pruebas nuevas para cada arreglo y cada formato.
- `make bench` antes y después de las fases A, C y G; los números se anotan en [motor-terminal.md](motor-terminal.md).
- Lo que un agente no puede probar en este Mac (teclear en la app) queda listado al final de cada entrega para que lo pruebes tú.
