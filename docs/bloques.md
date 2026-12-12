# Bloques de comandos

Cada comando que ejecutas forma un **bloque**: su prompt, lo que escribiste y su salida. Los bloques se ven sin estorbar al texto, que sigue siendo el de la terminal de siempre.

## Qué se ve

- Una **línea fina** separa un bloque del anterior.
- Si el comando **falló**, el bloque se tiñe de rojo, lleva una barra roja a la izquierda y, a la derecha del prompt, el código de salida y la duración (`✗ 1 · 120 ms`).
- Si **tardó** medio segundo o más, se ve la duración (`1,3 s`, `2 min 05 s`).
- Si lo **interrumpiste** con ⌃C, aparece «interrumpido» y la barra en gris.
- Mientras un comando **se ejecuta**, su barra es azul.
- Al pasar el ratón por encima, el bloque se ilumina un poco.

La insignia de la derecha solo se dibuja si en esa línea hay sitio libre, para no tapar un prompt derecho.

## Qué puedes hacer

| Acción | Cómo |
| --- | --- |
| Seleccionar un bloque | Clic en el margen izquierdo, a la altura del bloque. Otro clic lo deselecciona |
| Ir al bloque anterior / siguiente | ⌘↑ / ⌘↓. La vista se desplaza para mostrarlo. Pasado el último, vuelves abajo |
| Copiar la salida | ⌥⌘C: la del bloque seleccionado o, si no hay ninguno, la del último comando |
| Copiar el comando | ⇧⌘C, con la misma regla |
| Copiar comando, salida o ambos | Clic derecho sobre el bloque |
| Deseleccionar | Esc, o escribir cualquier cosa |

Todo esto está también en el menú **Bloques** y en la paleta (⌘P).

## Cuándo hay bloques

Los bloques salen de las marcas que la integración de shell (OSC 133) envía al dibujar el prompt, al empezar un comando y al terminar. Por eso:

- Necesitan `shellIntegration: true` (el valor por defecto) y zsh, fish o bash de Homebrew. El `/bin/bash` de macOS no tiene integración.
- Dentro de programas a pantalla completa (vim, htop, less) no se dibujan bloques.
- Si la aplicación usa el ratón (vim con `mouse=a`, htop), el margen izquierdo y el clic derecho van a la aplicación. Con ⇧ vuelven a la terminal.
- `clear` y ⌘K borran los bloques que desaparecen del historial.
- Se recuerdan los últimos 500 bloques de cada terminal.
