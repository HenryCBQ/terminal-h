# Motor de terminal: alternativas y decisión

El motor es la parte que interpreta lo que escribe el shell (colores, cursor, `vim`, `htop`, Claude Code) y guarda el estado de la pantalla. Lo que se dibuje encima, y cómo, depende de cuánto deje ver ese estado.

## Qué le pedimos al motor

No basta con «una terminal rápida». La lista completa de lo que queremos hacer decide el motor:

| Funcionalidad                                      | Qué necesita del motor                                                    |
| -------------------------------------------------- | ------------------------------------------------------------------------- |
| Rápida y ligera                                    | Procesar mucho texto sin trabarse y poca memoria por pestaña              |
| Programar con Claude, opencode, Antigravity        | Compatibilidad total con apps de terminal modernas (teclado kitty, colores, ratón, sincronización) |
| Clic para mover el cursor y seleccionar            | Saber dónde empieza el prompt y dónde está la entrada                     |
| **Bloques de comandos estilo Warp**                | Saber, línea por línea, qué es prompt, qué es entrada y qué es salida     |
| **Editor de entrada estilo Warp**                  | Saber cuándo el shell espera un comando y cuándo hay una app a pantalla completa |
| Buscar en la salida, copiar un bloque              | Leer el texto de la pantalla y del historial                              |
| Explorador, CSV/XLSX, monitores, inventario        | Nada: son vistas nativas al lado de la terminal, con cualquier motor     |

Las dos filas en negrita son las que separan a los candidatos: exigen **leer el estado de la terminal celda por celda**, no solo mostrarlo.

## Candidatos

| Opción | Qué es | Leer celdas y marcas de prompt | Dibujo | Instalación |
|---|---|---|---|---|
| **A. GhosttyKit** (retirado) | La app de Ghostty empotrada vía su API interna | No: caja cerrada | Ghostty (Metal) | Xcode + Zig + Metal Toolchain, ~3 min |
| **B. SwiftTerm** | Librería en Swift de Miguel de Icaza | Sí, en Swift | SwiftTerm (CoreText/Metal) | Solo Xcode |
| **C. libghostty-vt** | El núcleo de Ghostty como librería en C, API estable 1.x | **Sí, con API diseñada para eso** | Nuestro | XCFramework precompilado, o Zig ~40 s |
| D. alacritty_terminal | Núcleo de Alacritty (lo usa Zed) | Sí, pero en Rust | Nuestro | Rust + puente Swift↔Rust |
| E. xterm.js en WebView | La terminal de VS Code | Sí, en JavaScript | Navegador | Sencilla |
| F. libvterm | Librería en C clásica (Neovim) | Sí | Nuestro | Sencilla |
| G. Reescribir todo en Rust como Warp | Motor, UI y render propios | Sí | Nuestro, desde cero | Rust |

Descartes rápidos:

- **D (Alacritty)**: lo mismo que C pero sin API en C; habría que mantener un puente Rust↔Swift. C da lo mismo con menos piezas.
- **E (WebView)**: cada WebView arrastra un proceso de WebKit de decenas o cientos de MB y añade latencia de tecla. Va contra «rápida y ligera».
- **F (libvterm)**: estable pero antigua; no soporta el protocolo de teclado de kitty ni marcas de prompt, que usan Claude Code y los bloques.
- **G (todo en Rust)**: es lo que hizo Warp con un equipo entero y años de trabajo, incluido un framework de UI propio. No compensa para una persona.

Quedan A, B y C.

## libghostty-vt, la opción nueva

En noviembre de 2026 Ghostty publicó [libghostty-vt 1.0](https://lib.ghostty.org/vt/release-notes.html) (la 1.1.0 salió el 10 de diciembre de 2026): el mismo núcleo que usa Ghostty, como librería en C con licencia MIT y la promesa de que **todo lo compilado contra una 1.x sigue funcionando con las siguientes 1.x**. [JetBrains la usa desde la versión 2026.3](https://blog.jetbrains.com/platform/2026/10/jetbrains-terminal-now-uses-ghostty/) para la terminal de todos sus IDE, dibujando ellos mismos.

Revisé los encabezados (14.000 líneas documentadas) y tiene exactamente lo que piden los bloques y el editor de entrada:

- **Marcas de prompt por celda y por fila**: cada celda dice si es prompt, entrada o salida (`GHOSTTY_CELL_DATA_SEMANTIC_CONTENT`), y hay un aviso cuando el shell empieza un prompt, una entrada, una salida o termina un comando.
- **Estado para dibujar con «filas sucias»** (`ghostty_render_state_*`): solo se redibuja lo que cambió, y la terminal queda bloqueada lo mínimo.
- **Saber si hay una app a pantalla completa** (`vim`, `htop`): para ocultar el editor de entrada.
- Búsqueda, selección, historial, hipervínculos, grafemas complejos, imágenes kitty, y codificadores de teclado y ratón (incluido el de kitty).
- Título, carpeta actual, portapapeles (OSC 52), notificaciones y progreso.

Lo que **no** trae, y nos toca a nosotros: abrir el shell (PTY), dibujar el texto y el método de entrada (IME). El PTY son unas decenas de líneas; el IME ya lo tenemos escrito; dibujar es el trabajo grande.

## Medidas

Medido el 12 de diciembre de 2026 en este Mac (Apple Silicon, macOS 27.2.1). Archivo de prueba: 25 MB y 188.766 líneas con colores ANSI, Unicode y emoji. Mejor de tres ejecuciones.

| Medida                        | A. GhosttyKit              | B. SwiftTerm               | C. libghostty-vt         |
| ----------------------------- | -------------------------- | -------------------------- | ------------------------ |
| Procesar 25 MB                | 0,14 s (~174 MB/s, dibujando) | 0,20 s (~124 MB/s, dibujando) | 0,11 s (~222 MB/s, sin dibujar) |
| Peso del motor en la app      | ~10 MB                     | ~2–3 MB                    | ~1,2 MB                  |
| App completa                  | ~16 MB                     | ~3,5 MB                    | ~3–4 MB (estimado)       |
| Memoria en reposo (app)       | 90–91 MB                   | 77–78 MB                   | sin medir (depende del render) |
| Memoria del motor con 25 MB de historial | —               | —                          | 27 MB                    |
| Arranque hasta el prompt      | ~210 ms                    | ~135 ms                    | sin medir                |
| Compilar el motor             | ~3 min, Zig + Metal Toolchain | nada                    | ~40 s con Zig, o nada si se usa el precompilado |

La columna C mide solo el motor; las de A y B miden la app entera dibujando. La comparación justa de C llegará con el primer prototipo con render.

## Comparación final

| Criterio                         | A. GhosttyKit | B. SwiftTerm | C. libghostty-vt |
| -------------------------------- | :-----------: | :----------: | :--------------: |
| Velocidad                        | ●●●           | ●●           | ●●● (motor) + lo que logre nuestro render |
| Ligereza                         | ●●            | ●●●          | ●●●              |
| Compatibilidad con apps modernas | ●●●           | ●●           | ●●●              |
| Bloques y editor estilo Warp     | ●             | ●●●          | ●●●              |
| Estabilidad de la API            | ● (interna)   | ●●           | ●●● (1.x estable) |
| Instalación sencilla             | ●             | ●●●          | ●●●              |
| Trabajo inicial                  | ●●● (hecho)   | ●●           | ● (render propio) |

## Recomendación

**C: libghostty-vt con un renderizador propio.** Es la única opción que no obliga a elegir entre velocidad y control. Tiene la exactitud y la velocidad de Ghostty y una API estable pensada para lo que queremos construir. Además es la más ligera y simplifica la instalación. Es la misma arquitectura que JetBrains y que Warp (motor por un lado, dibujo y UI propios por otro).

El precio es escribir el dibujo del texto. Para reducir el riesgo:

1. **Sin romper nada**: GhosttyKit sigue funcionando detrás de `TerminalSurface` mientras se construye la versión nueva al lado, como un segundo motor que se puede activar en la configuración.
2. **Prototipo**: PTY + libghostty-vt + dibujo con CoreText por filas sucias. CoreText ya hace emoji y fuentes de respaldo. Objetivo: usar `vim`, `htop` y Claude Code con normalidad, y medir arranque, memoria y latencia contra A.
3. **Si el prototipo convence**, se retira GhosttyKit, y con él el Metal Toolchain de la instalación. Zig sigue haciendo falta: libghostty-vt se compila desde el código fuente (en cada Mac o, para las versiones publicadas, en GitHub); no se usan binarios de terceros. Si hace falta más velocidad al hacer scroll, se pasa el dibujo a Metal con un atlas de glifos.
4. **Bloques y editor de entrada** se construyen encima, usando las marcas de prompt.

Si el prototipo no alcanza a GhosttyKit en fluidez, la vuelta atrás es gratis: GhosttyKit sigue ahí.

## Prototipo: resultados (12 de diciembre de 2026)

Medido con los dos motores conviviendo, antes de la migración.

**Qué funciona:** shell con integración (título, directorio, prompt de Starship), colores de 16, 256 y 24 bits, negrita, cursiva, subrayado, tachado, tenue e inverso, tildes y ñ, CJK y emoji de doble ancho, caracteres de cajas y bloques dibujados como geometría, `vim` a pantalla completa, rueda del ratón (historial en el shell, flechas en apps de pantalla alterna, eventos de ratón si la app los pide), selección con arrastre, doble y triple clic, copiar y pegar (con pegado entre corchetes), arrastrar archivos, IME y teclas muertas, cursor parpadeante en barra, bloque o subrayado, y tamaño de letra con ⌘+ y ⌘−.

**Medidas** (mediana de 4 ejecuciones alternas, la misma ventana de 1000 × 640, app en release):

| Medida                                      | GhosttyKit | libghostty-vt + CoreText |
| ------------------------------------------- | ---------- | ------------------------ |
| Desde abrir la app hasta que arranca el shell | 159 ms     | **114 ms**               |
| Memoria en reposo                           | 91 MB      | **80 MB**                |
| Memoria máxima durante `cat` de 25 MB       | 97 MB      | **88 MB**                |
| `cat` de 25 MB                              | **0,16 s** | 0,21 s                   |
| Biblioteca del motor en disco               | 143 MB     | **3,1 MB**               |

De esos 80 MB, unos 60 son gráficos de la ventana (búferes de CoreAnimation y del servidor de ventanas). Los tienen igual los dos motores, así que reducirlos es tarea de la UI, no del motor.

**Lectura:** el motor nuevo arranca antes y gasta menos. Vuelca texto masivo un 30 % más lento, a unos 120 MB/s, que de sobra no se nota en el uso normal. Lo que no se puede medir desde aquí es la sensación al teclear y al hacer scroll: eso queda para probarlo en el uso diario.

## Migración (12 de diciembre de 2026)

El paso 3 está hecho: libghostty-vt es el único motor. Se borraron GhosttyKit, su script de compilación, `ghostty.conf` y el Metal Toolchain de la instalación.

- **Tamaño:** la app pasa de 19 MB a **3,1 MB** (binario de 1,9 MB).
- **Reposo:** 0,1–0,3 % de CPU (el parpadeo del cursor) y 83 MB de memoria.
- **Integración de shell y terminfo:** salen de la misma versión de Ghostty. Los scripts de integración se copian del código de libghostty-vt y el `xterm-ghostty` se compila con `tic` al armar la app. Se suma bash de Homebrew; el `/bin/bash` 3.2 de macOS se queda sin integración.
- **Añadido en la migración:**
  - clic para mover el cursor en el prompt (con las marcas OSC 133);
  - ⌘clic en enlaces, tanto OSC 8 como URLs sueltas, con la mano al pasar por encima con ⌘;
  - escritura del portapapeles por OSC 52 (la lectura se niega: un programa no puede leer tu portapapeles);
  - el puntero se oculta al teclear;
  - la campana avisa en el Dock si la ventana no está al frente;
  - un indicador de desplazamiento que aparece al subir por el historial.

**Sin hacer todavía:**

- Ligaduras: las celdas se dibujan glifo a glifo.
- Imágenes del protocolo de Kitty.

La búsqueda en el historial (fase C), los [bloques de comandos](bloques.md) y el editor de la línea de comandos (fase F) se hicieron después; el orden de lo pendiente está en [plan-por-fases.md](plan-por-fases.md).

## Cómo medir

```bash
make bench                  # arma la app en release y la mide 3 veces
BENCH_RUNS=5 make bench     # más ejecuciones
```

`scripts/bench.sh` genera un archivo de 25 MB con colores ANSI, acentos, emoji y CJK en una carpeta temporal que se borra al terminar y lanza la app con una carpeta de configuración temporal (`TERMINAL_H_CONFIG_DIR`) cuyo shell es un script que:

1. anota la hora al arrancar (**arranque**: esa hora menos la del lanzamiento);
2. espera dos segundos (**reposo**: `phys_footprint` de `footprint -p`);
3. hace `cat` del archivo y anota cuánto tardó (**cat**);
4. termina, con lo que la app se cierra sola (**pico**: `phys_footprint_peak` antes de salir).

Imprime cada ejecución y la mediana. Compara siempre contra la versión anterior en el mismo Mac y **en ejecuciones intercaladas**: el arranque varía 15–20 ms de un minuto a otro según la carga de la máquina.

Para ver dónde se va el tiempo de un fotograma, abre Instruments con la plantilla *Points of Interest*: cada lectura del motor sale como `frame` y cada dibujo como `draw` (subsistema `dev.personal.terminal-h`).
