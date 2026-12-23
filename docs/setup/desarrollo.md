# Desarrollo

## Comandos

| Comando        | Qué hace                                                            |
| -------------- | ------------------------------------------------------------------- |
| `make engine`  | Compila libghostty-vt y copia su integración de shell en `vendor/` (primera vez o al cambiar de versión) |
| `make build`   | Compila todos los módulos en modo debug                             |
| `make test`    | Ejecuta las pruebas                                                 |
| `make lint`    | Revisa el formato sin tocar archivos                                |
| `make format`  | Formatea el código                                                  |
| `make arch`    | Comprueba las fronteras entre módulos y que no haya comentarios     |
| `make verify`  | `lint` + `arch` + `build` + `test`: lo mínimo antes de entregar algo |
| `make run`     | Arma la app en modo debug en `build/` y la abre                     |
| `make app`     | Arma la app en modo release en `build/`                             |
| `make dmg`     | Arma la app en release y la empaqueta en `build/terminal-h-<versión>.dmg` |
| `make bench`   | Arma la app en release y mide arranque, memoria y un `cat` de 25 MB ([cómo](../motor-terminal.md#cómo-medir)) |
| `make install` | Igual que `./install.sh`                                            |
| `make cert`    | Crea solo el certificado de firma propio (`install.sh` también lo crea si falta) |
| `make release` | Publica la versión de `VERSION`: verifica, compila y firma el `.dmg` en este Mac, sube la etiqueta `v<versión>` y lo publica |
| `make icon`    | Regenera `Resources/AppIcon.icns`                                   |
| `make help`    | Lista estos comandos                                                |
| `make clean`   | Borra `.build/`, `build/`, la caché de compilación del motor y los temporales (no toca `vendor/`) |

## Archivos temporales

Ningún comando acumula basura:

- `make build`, `make test`, `make verify`, `make app` y `make run` borran al terminar las carpetas `TemporaryDirectory.*` vacías que Swift deja en `$TMPDIR` en cada compilación.
- `make app` y `make run` reemplazan la app anterior de `build/`; `./install.sh` borra `build/` después de copiar la app.
- `make engine` borra el código de libghostty-vt (más de 1 GB) cuando termina; con `TERMINAL_H_KEEP_ENGINE_SOURCE=1` lo conserva, por ejemplo para regenerar el mapa de teclas.
- `make bench` genera su archivo de 25 MB en una carpeta temporal que borra al acabar.
- `make dmg` borra el `.dmg` anterior de `build/` y arma el nuevo en una carpeta temporal.
- `.build/` sí se conserva entre compilaciones: es la caché incremental de Swift y hace que compilar de nuevo tarde segundos. `make clean` la borra.

## Publicar una versión

Las versiones se compilan, firman y publican desde tu Mac, con `make release`. No hay compilación en GitHub: el motor ya está compilado en `vendor/`, así que tarda unos pocos minutos.

1. Sube el número en `VERSION` (por ejemplo `0.2.0`), haz commit y push a `main`.
2. Ejecuta `make release`. Hace, en orden:
   - Comprueba que tienes `gh` con sesión iniciada y el certificado «terminal-h firma local» en el llavero, que `main` está limpio y subido, y que la versión no existe.
   - Ejecuta `make verify` y `make dmg`, y comprueba que la app quedó firmada con ese certificado.
   - Crea la etiqueta `v0.2.0`, la sube y publica `terminal-h-0.2.0.dmg` en [Releases](https://github.com/HenryCBQ/terminal-h/releases) con `gh`.
   - Borra `build/`.
3. Desde ese momento, `get.sh` instala la versión nueva.

**El certificado es el del Mac que publica.** Todas las versiones deben firmarse con el mismo para que macOS conserve los permisos de la app al actualizar. Por eso publica siempre desde el mismo Mac. Si lo pierdes o lo borras, `make cert` crea otro, y cada instalación pedirá los permisos una vez más. Para tener una copia de seguridad, exporta «terminal-h firma local» desde **Acceso a Llaveros** (Archivo › Exportar ítems, formato `.p12`, con contraseña) y guárdala en un lugar seguro, nunca en el repositorio.

## Añadir una acción nueva

1. Añade un caso a `AppCommand` (`Sources/TerminalCore/Commands/AppCommand.swift`) con su título en español y su atajo.
2. Atiéndelo en `AppDelegate.perform(_:)`. Si actúa sobre la terminal activa, añade también un caso a `TerminalAction` (`Sources/TerminalEngine/TerminalSurface.swift`) y resuélvelo en `VTSurfaceView.perform(_:)`.
3. Si debe salir en un menú concreto, añádelo en `MainMenu.swift` con `add(.tuComando, …)`.
4. Ya aparece en la paleta. Actualiza la tabla de atajos del `README.md`.

## Añadir snippets

Edita `Resources/snippets/default.json`. Cada entrada tiene `category`, `title`, `command` y, opcionalmente, `keywords` y `danger`. `make test` falla si el JSON está roto o si hay dos snippets con la misma categoría y comando.

## Reglas del repositorio

Están en [AGENTS.md](../../AGENTS.md). Las más importantes: no se hacen commits sin permiso explícito, el código no lleva comentarios, el código va en inglés y la interfaz en español, y la documentación se actualiza en el mismo cambio.
