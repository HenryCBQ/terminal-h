# terminal-h

Terminal personal para macOS: nativa (Swift + AppKit), rápida y ligera.

- Motor: **libghostty-vt**, el intérprete de terminal de [Ghostty](https://ghostty.org), con dibujo propio en CoreText.
- App de ~3 MB; ~0,2 % de CPU en reposo (solo el parpadeo del cursor).
- Paleta de comandos con más de 120 snippets en español (git, gh, aws, docker, brew, node, python…).
- Bloques de comandos: cada comando se separa del anterior, los que fallan se marcan en rojo con su código y se ve cuánto tardó. Se recorren con ⌘↑/⌘↓ y se copian con ⌥⌘C (salida) y ⇧⌘C (comando). Ver [docs/bloques.md](docs/bloques.md).
- Integración de shell (zsh/bash/fish): clic para mover el cursor, título y directorio actual.

## Instalar (gratis, sin cuenta de Apple)

Requisitos: Apple Silicon, macOS 14+, **Xcode** (App Store) y Homebrew. El instalador se encarga de Zig.

```bash
git clone <tu-repo> terminal-h && cd terminal-h && ./install.sh
```

Detalles y problemas comunes: [docs/setup/instalacion.md](docs/setup/instalacion.md).

## Atajos

| Atajo | Acción |
|---|---|
| ⌘P / ⇧⌘P | Paleta de comandos (acciones + snippets) |
| ⌘T / ⌘N | Nueva pestaña / ventana (heredan el directorio actual) |
| ⌘D / ⇧⌘D | Dividir a la derecha / hacia abajo |
| ⌘] / ⌘[ | Panel siguiente / anterior |
| ⇧⌘] / ⇧⌘[ · ⌘1…9 | Cambiar de pestaña |
| ⌘W | Cerrar panel (pregunta si hay un programa en marcha) |
| ⌘B | Mostrar u ocultar la barra lateral |
| ⌘K | Limpiar pantalla |
| ⌘+ / ⌘- / ⌘0 | Tamaño de letra |
| ⌘, | Abrir configuración |
| ⇧⌘R | Recargar configuración y snippets |
| ⌃⌘F | Pantalla completa |
| Clic en la línea de comandos | Mueve el cursor ahí |
| ⌘↑ / ⌘↓ | Bloque anterior / siguiente |
| ⌥⌘C / ⇧⌘C | Copiar la salida / el comando del bloque |
| Clic en el margen izquierdo | Selecciona el bloque |
| ⌘clic en un enlace | Abre las páginas web y los correos; los `file://` se muestran en Finder. Con ⌘ pulsado, el destino sale al pasar el ratón |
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

Hecho: motor propio, pestañas, paneles, paleta con snippets, bloques de comandos, los arreglos del motor (historial, PTY, salida sincronizada) y la base para paneles y barra lateral. Lo siguiente: identidad visual y búsqueda, visor de archivos (código, JSON, Markdown, CSV, XLSX), explorador y monitor del sistema, y el editor de la línea de comandos. Orden y motivos en [docs/plan-por-fases.md](docs/plan-por-fases.md). Estado detallado en [docs/README.md](docs/README.md#hoja-de-ruta).

Licencias de terceros: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
