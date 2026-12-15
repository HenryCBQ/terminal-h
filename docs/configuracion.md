# Configuración

Todo vive en `~/.config/terminal-h/`. Abre la configuración con ⌘, y aplica los cambios con ⇧⌘R, sin reiniciar: la fuente, el historial, el cursor y su parpadeo cambian también en las terminales ya abiertas. `shell`, `shellIntegration` e `inputEditor` (el prompt encima del editor) solo afectan a las terminales nuevas.

Si tu `config.json` se creó con una versión anterior, puede tener `"scrollback": 10000` escrito. La app no reescribe tu archivo (solo cambia la clave `"theme"` cuando eliges un tema): sube el número a mano si quieres más historial.

## `config.json`

| Clave              | Por defecto | Qué hace                                                                                  |
| ------------------ | ----------- | ----------------------------------------------------------------------------------------- |
| `fontFamily`       | (vacío)     | Fuente monoespaciada instalada, por ejemplo `"JetBrains Mono"`. Vacío usa SF Mono           |
| `fontSize`         | `14`        | Tamaño en puntos. Admite decimales                                                        |
| `scrollback`       | `50000`     | Líneas de historial por terminal (se guardan unas pocas más, en bloques). `0` lo desactiva. Además hay un tope de 128 MB por terminal, que solo se alcanza con ventanas muy anchas llenas de colores. La memoria solo se usa a medida que el historial se llena |
| `shell`            | (vacío)     | Shell a usar. Vacío usa el de tu usuario                                                  |
| `optionAsMeta`     | `false`     | `true` hace que ⌥ actúe como Alt (útil en Emacs o para saltar palabras), pero impide escribir tildes y ñ con ⌥ |
| `cursorStyle`      | `"bar"`     | `bar`, `block` o `underline`                                                              |
| `cursorBlink`      | `true`      | Cursor parpadeante                                                                        |
| `theme`            | `"medianoche"` | Tema: `medianoche`, `grafito`, `oceano`, `brasa` o `papel` (claro). También se elige desde la paleta o **Ver › Tema** |
| `inputEditor`      | `true`      | Editor de comandos bajo la terminal, con tu prompt encima. Necesita `shellIntegration` |
| `statusBar`        | `true`      | Barra de estado inferior (carpeta, rama de git, resultado del último comando)            |
| `shellIntegration` | `true`      | Integración de shell (zsh, fish y bash de Homebrew): [bloques de comandos](bloques.md), clic para mover el cursor, título y directorio actual |

Si el archivo tiene un error, la app lo avisa con un diálogo que dice dónde está: al arrancar usa los valores por defecto y, si lo estabas editando con la app abierta, mantiene la configuración que tenía hasta que lo corrijas. Nunca reescribe el archivo. También lo anota en el registro del sistema (`log stream --predicate 'process == "TerminalH"'`).

Las claves `engine` de versiones anteriores se ignoran. Los archivos `ghostty.conf` y `ghostty.generated.conf` que dejaron esas versiones ya no se leen; puedes borrarlos.

## Otra carpeta de configuración

`TERMINAL_H_CONFIG_DIR` hace que la app use otra carpeta en lugar de `~/.config/terminal-h/`. Sirve para probar una configuración sin tocar la tuya:

```bash
mkdir -p /tmp/th-prueba && echo '{"fontSize": 15}' > /tmp/th-prueba/config.json
TERMINAL_H_CONFIG_DIR=/tmp/th-prueba /Applications/terminal-h.app/Contents/MacOS/TerminalH
```

## `snippets.json`

Tus propios comandos para la paleta. Si uno tiene la misma categoría y comando que uno incluido, el tuyo lo reemplaza.

```json
[
  { "category": "personal", "title": "Ir a mis proyectos", "command": "cd ~/Projects", "keywords": "carpeta" },
  { "category": "git", "title": "Rama nueva", "command": "git switch -c {{rama:feature/}}" },
  { "category": "docker", "title": "Borrar todo", "command": "docker system prune -af", "danger": true }
]
```

- `{{nombre}}` o `{{nombre:valor}}` abren un hueco que la paleta te pide rellenar. Lo que escribes se entrecomilla solo según dónde esté el hueco: `mv {{origen}} {{destino}}` con `mi archivo.txt` queda `mv 'mi archivo.txt' …`, y dentro de `"…"` se escapan `"`, `$` y las comillas invertidas. `{{nombre*}}` lo pega tal cual, para huecos que son varias palabras (un comando entero).
- El nombre de un hueco empieza por letra, número o `_` (después admite también espacios y `-`). Por eso `${{ secrets.TOKEN }}` o `{{.Names}}` no son huecos: se quedan tal cual en el comando.
- ⌘↵ no ejecuta mientras quede un hueco sin valor ni valor por defecto: te lleva a él.
- `"danger": true` hace que el comando se escriba pero nunca se ejecute desde la paleta.
