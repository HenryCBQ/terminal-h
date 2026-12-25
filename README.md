# terminal-h

Terminal personal para macOS: nativa (Swift + AppKit), rápida y ligera.

## Instalar

Necesitas un Mac con Apple Silicon (M1 o posterior) y macOS 14 o superior. Nada más: ni Xcode, ni Homebrew, ni cuenta de Apple.

Abre la app **Terminal** del Mac, pega esto y pulsa ↵:

```bash
curl -fsSL https://raw.githubusercontent.com/HenryCBQ/terminal-h/main/get.sh | sh
```

Descarga la última versión, la copia a `/Applications`, crea el comando `th` y la abre. Para **actualizar**, vuelve a ejecutar el mismo comando.

<details>
<summary>Otras formas de instalar</summary>

- **Descargar el `.dmg`** desde [Releases](https://github.com/HenryCBQ/terminal-h/releases/latest) y arrastrar terminal-h a Aplicaciones. Como la app no está notarizada por Apple, la primera vez macOS la bloquea: abre **Ajustes del Sistema › Privacidad y seguridad** y pulsa **Abrir de todos modos**. Solo hace falta una vez.
- **Compilar desde el código** (necesita Xcode y Homebrew):

  ```bash
  git clone https://github.com/HenryCBQ/terminal-h.git && cd terminal-h && ./install.sh
  ```

</details>

Detalles y problemas comunes: [docs/setup/instalacion.md](docs/setup/instalacion.md).

## Qué tiene

- Motor: **libghostty-vt**, el intérprete de terminal de [Ghostty](https://ghostty.org), con dibujo propio en CoreText.
- App de unos pocos MB; ~0,2 % de CPU en reposo (solo el parpadeo del cursor).
- Paleta de comandos con más de 120 snippets en español (git, gh, aws, docker, brew, node, python…).
- Bloques de comandos: cada comando se separa del anterior, los que fallan se marcan en rojo con su código y se ve cuánto tardó. Se recorren con ⌘↑/⌘↓ y se copian con ⌥⌘C (salida) y ⇧⌘C (comando). Ver [docs/bloques.md](docs/bloques.md).
- Integración de shell (zsh, fish y bash de Homebrew): clic para mover el cursor, título y directorio actual.
- Editor de comandos al estilo de un editor del Mac: selección con ratón y ⇧, ⌘Z, varias líneas, colores, sugerencias del historial, ⇥ para completar y ⌃R para buscar en el historial. Tu prompt (Starship o el que uses) se ve encima del editor, y la salida queda limpia, con solo `❯` delante de cada comando (zsh, fish y bash de Homebrew).
- Pestañas propias con el icono del programa y su estado, barra de estado con carpeta, rama de git y resultado del último comando, y cinco temas (uno claro).
- Visor de archivos en pestañas: código con colores, JSON, Markdown (con tablas), CSV y XLSX editables; los enlaces entre archivos Markdown se siguen. Usan todo el ancho y todos tienen zoom. Abrir otro archivo reutiliza la pestaña si no lo has editado; ⌘clic en la barra lateral lo abre aparte.
- Imágenes, PDF, vídeo y demás se abren con su app de macOS; la barra espaciadora en el explorador los enseña con Vista Rápida, sin salir de la terminal.
- Barra lateral con explorador de archivos (estado de git, peso de archivos y carpetas, ocultos, discos), salud del sistema (CPU, GPU, memoria, discos, red), procesos agrupados por app con colores de uso, puertos TCP y UDP y red, y apps instaladas.
- Uso diario explicado en [docs/uso.md](docs/uso.md).

## Atajos

| Atajo | Acción |
|---|---|
| ⌘P / ⇧⌘P | Paleta de comandos (acciones, snippets y temas) |
| ⌘T / ⌘N | Nueva pestaña (siempre en tu carpeta de inicio, `~`) / ventana (hereda el directorio actual) |
| ⇧⌘] / ⇧⌘[ · ⌘1…8 · ⌘9 | Pestaña siguiente / anterior · ir a esa pestaña · a la última (también se arrastran para reordenarlas) |
| ⌥⌘T | Duplicar pestaña (también con clic derecho en ella) |
| ⇧⌘W | Cerrar pestaña |
| ⌘D / ⇧⌘D | Dividir a la derecha / hacia abajo |
| ⌘] / ⌘[ | Panel siguiente / anterior |
| ⌘W | Cerrar panel (pregunta si hay un programa en marcha o cambios sin guardar) |
| ⌘F · ⌘G / ⇧⌘G | Buscar en la salida o en el archivo abierto · siguiente / anterior |
| ⇧⌘O | Buscar archivos por nombre en la carpeta (barra lateral) |
| espacio (en el explorador) | Vista Rápida del archivo seleccionado |
| ⌃R o ⇧⌘H | Historial de comandos con búsqueda |
| ⇥ | Completar comando o ruta en el editor de comandos |
| ⌘O · ⌘S | Abrir archivo · guardar el archivo abierto |
| ⌘B | Mostrar u ocultar la barra lateral |
| ⌃⌘1…4 | Barra lateral: archivos, sistema, procesos, apps |
| ⌘K | Limpiar pantalla |
| ⌘+ / ⌘- / ⌘0 | Con un archivo abierto, zoom del archivo; en la terminal, de toda la app |
| ⌘, | Abrir configuración |
| ⇧⌘R | Recargar configuración y snippets |
| ⌃⌘F | Pantalla completa |
| Clic en la línea de comandos | Mueve el cursor ahí (sin el editor de comandos) |
| ⌘↑ / ⌘↓ | Bloque anterior / siguiente |
| ⌥⌘C / ⇧⌘C | Copiar la salida / el comando del bloque |
| Clic en el margen izquierdo | Selecciona el bloque |
| ⌘clic en un enlace | Abre las páginas web y los correos |
| ⌘clic en una ruta o un nombre de `ls` | Abre el archivo en su propia pestaña; `archivo:42` salta a la línea 42. ⌃clic muestra «Abrir» y «Copiar ruta» |
| ⌘clic o ⌘↵ en el explorador | Abre el archivo en otra pestaña, sin reutilizar la actual |
| ⌥clic · ⌘D · ⇧⌘L · ⌥⌘↑/↓ | Editor de archivos: varios cursores, como en VS Code (ver [uso](docs/uso.md#editar-archivos)) |
| ⌥Z | Editor de archivos: ajustar líneas largas o no |
| Arrastrar la barra de desplazamiento | Recorre el historial; un clic en el carril salta a ese punto |
| ⇧ + ratón | Selecciona texto aunque el programa use el ratón (vim, htop) |

En la paleta: **↵** escribe el comando en la terminal sin ejecutarlo; **⌘↵** lo ejecuta. Los comandos marcados ⚠︎ nunca se ejecutan directo.

## Personalizar

Todo vive en `~/.config/terminal-h/`. Referencia completa: [docs/configuracion.md](docs/configuracion.md).

## Desarrollo

```bash
make engine    # la primera vez: compila libghostty-vt
make verify    # formato + arquitectura + compilación + pruebas
make run       # compila y abre la app
```

Guía completa en [docs/setup/desarrollo.md](docs/setup/desarrollo.md). Si eres un agente de código, empieza por [AGENTS.md](AGENTS.md).

## Hoja de ruta

Hecho: motor propio, paleta con snippets, bloques de comandos, los arreglos del motor, identidad visual y búsqueda, visor de archivos, barra lateral con archivos y sistema, y el editor de comandos (fases A a F). Lo siguiente, sin fecha: perfiles para Claude y otros agentes, notificaciones y restaurar la sesión (fase G). Orden y motivos en [docs/plan-por-fases.md](docs/plan-por-fases.md). Estado detallado en [docs/README.md](docs/README.md#hoja-de-ruta).

Licencias de terceros: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
