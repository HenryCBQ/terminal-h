# terminal-h

Terminal personal para macOS: nativa (Swift + AppKit), rápida y ligera.

- Motor: **libghostty-vt**, el intérprete de terminal de [Ghostty](https://ghostty.org), con dibujo propio en CoreText.
- App de ~3 MB; ~0,2 % de CPU en reposo (solo el parpadeo del cursor).
- Paleta de comandos con más de 120 snippets en español (git, gh, aws, docker, brew, node, python…).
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
| ⌘W | Cerrar panel |
| ⌘K | Limpiar pantalla |
| ⌘+ / ⌘- / ⌘0 | Tamaño de letra |
| ⌘, | Abrir configuración |
| ⇧⌘R | Recargar configuración y snippets |
| ⌃⌘F | Pantalla completa |
| Clic en la línea de comandos | Mueve el cursor ahí |
| ⌘clic en un enlace | Lo abre (enlaces OSC 8 y URLs en texto) |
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

- [x] v0: terminal, pestañas, paneles divididos, paleta de comandos, clic-para-mover-cursor, instalador
- [x] Arquitectura en módulos y documentación para agentes
- [ ] UI estilo Warp: barra de pestañas propia, editor de entrada, bloques de comandos, barra de estado
- [ ] v1: explorador de archivos + visor
- [ ] v2: CSV / XLSX editable
- [ ] v3: monitor del sistema (CPU, memoria, red, disco) y procesos
- [ ] v4: inventario de apps (brew, .app, npm, pipx, cargo, mas)

Licencias de terceros: [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
