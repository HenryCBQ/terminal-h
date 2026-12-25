# Uso diario

Cómo se trabaja con terminal-h: pestañas, el editor de comandos, buscar, abrir archivos, la barra lateral y los temas. Los atajos completos están en el [README](../README.md#atajos).

## Pestañas y paneles

Las pestañas están en la barra superior, junto a los botones de la ventana. Cada pestaña muestra:

- **un icono** según lo que corre: terminal en reposo, ✦ para Claude, Codex u opencode, un lápiz para vim o nano, una caja para node, un martillo para `make`, `swift` o `cargo`…;
- **el nombre** de la carpeta, o el del programa mientras corre;
- **un punto** de color de acento mientras algo corre, y rojo si el último comando falló.

Con muchas pestañas se van estrechando; si aun así no caben, la barra se desplaza con la rueda o el trackpad, la pestaña activa siempre queda a la vista y aparece un botón ⌄ con la lista de todas para saltar a cualquiera. Arrástralas para reordenarlas. Al pasar el ratón por encima aparece la ✕ para cerrarlas, y el clic central también las cierra. ⌘T abre una pestaña en tu carpeta de inicio (`~`), y la barra lateral va con ella; ⌘1…8 salta a esa pestaña y ⌘9 a la última. ⌘N abre otra ventana.

Dentro de una pestaña, ⌘D y ⇧⌘D la dividen en paneles de terminal. Los archivos se abren en una pestaña al lado de la actual; cerrarla (✕ o ⌘W) no toca la terminal.

**Duplicar:** ⌥⌘T, o clic derecho en la pestaña › «Duplicar pestaña», abre otra igual al lado: la misma carpeta y las mismas divisiones, con terminales nuevas (lo que estuviera corriendo no se copia), o el mismo archivo. En ese menú también están «Cerrar las demás» y «Cerrar las de la derecha».

**Una pestaña para ir mirando archivos:** si abres un archivo y luego otro sin haber editado el primero, el segundo ocupa la misma pestaña; su nombre sale en cursiva mientras es reutilizable. Para tener los dos abiertos, abre el segundo con **⌘clic** (o ⌘↵) en el explorador. La pestaña también se queda fija en cuanto editas el archivo, o con doble clic en ella.

**Tamaño:** en una terminal, ⌘+ y ⌘- agrandan o achican toda la app (terminales, editor de comandos, pestañas, barra de estado, barra lateral y visores), y ⌘0 vuelve al tamaño de `fontSize`. Con un archivo abierto, las mismas teclas cambian solo el tamaño del archivo.

## La barra de estado

Abajo se ven la carpeta del panel activo, la rama de git y cómo terminó el último comando («Correcto · 1,2 s», «Falló con código 1») o lo que está corriendo. La rama se actualiza sola al cambiarla, también desde otra terminal o desde un editor. El tipo y las líneas de un archivo están en la cabecera del visor. Se oculta con `"statusBar": false`.

## El editor de comandos

Cuando el shell espera un comando, abajo aparece un editor de texto de macOS de verdad. Es el único sitio donde se escribe: la terminal oculta su cursor, y si haces clic en ella o tecleas con el foco en ella, el texto va al editor.

Encima del editor se ve tu prompt de siempre, con sus colores: carpeta, rama de git, versión de Node, etc. (Starship, oh-my-zsh o el que tengas). En la salida, cada comando queda solo con un `❯` delante, verde si el anterior salió bien y rojo si falló, así la salida no se mezcla con el prompt. Funciona con zsh, fish y bash de Homebrew (4.4 o más nuevo); con el `/bin/bash` de macOS el prompt se queda en la terminal. Con `inputEditor` en `false` el prompt vuelve a la terminal en las pestañas nuevas.

| Tecla | Qué hace |
| --- | --- |
| ↵ | Ejecuta |
| ⇧↵ | Nueva línea (comandos de varias líneas) |
| ← → ⌥← ⌥→, ⇧ + flechas, ratón | Moverse y seleccionar como en cualquier editor del Mac |
| ⌘Z / ⇧⌘Z | Deshacer y rehacer |
| ↑ / ↓ | Comandos anteriores que empiezan como lo escrito |
| → al final | Acepta la sugerencia en gris (el último comando que empieza igual) |
| ⇥ | Completa comandos y rutas; si hay varias opciones, muestra la lista |
| ⌃R o ⇧⌘H | Historial con búsqueda difusa; los comandos que fallaron salen marcados |
| ⌃C | Borra lo escrito; vacío, manda ⌃C al shell. ⌘C sin nada seleccionado en el editor copia la selección de la terminal |
| ⌃D | Vacío, cierra el shell |
| ⌃L | Limpia la pantalla |
| esc | Cierra la lista, borra la sugerencia o, si no hay ninguna, borra lo escrito (⌘Z lo recupera) |

Un comando de más de ocho líneas se desplaza dentro del editor, así que puedes seleccionar con el ratón o con ⇧ + flechas cualquier tramo y borrarlo. Con varias líneas escritas, ⌘↑ y ⌘↓ van al principio y al final del comando en vez de saltar entre bloques. ⌘V y arrastrar un archivo a la terminal escriben en el editor, en el cursor; un snippet de la paleta se ejecuta sin borrar lo que tenías a medias.

El comando se colorea mientras escribes: en verde y negrita si el programa existe, las opciones, las cadenas y las variables cada una de su color.

El historial junta el de tu shell (zsh, bash y fish) con lo que ejecutas en terminal-h. Se lee la primera vez que lo usas, en segundo plano.

Mientras corre un programa (Claude Code, vim, `ssh`, `python`…) el editor se oculta y las teclas van directas al programa, desde la primera (una contraseña de `sudo` escrita enseguida va a `sudo`).

El editor funciona con la integración de shell: si la desactivas (`"shellIntegration": false`), o con `"inputEditor": false`, la terminal se comporta como siempre. Con el `/bin/bash` de macOS, o con el editor desactivado, tu prompt sigue saliendo en la terminal tal cual.

Si pegas varias líneas en un programa que no protege el pegado (el `/bin/bash` de macOS, un `ssh` a otra máquina), terminal-h pregunta «¿Pegar varias líneas?» antes, porque cada línea se ejecutaría al llegar. Esto pasa con o sin integración de shell.

## Buscar en la salida

⌘F abre la búsqueda en la esquina del panel de terminal (en un archivo abierto busca dentro del archivo, y en una tabla CSV o XLSX lleva al filtro). Resalta todas las coincidencias, también en el historial, y dice «3 de 12». ↵ o ⌘G va a la siguiente (de la más reciente hacia atrás); ⇧↵ o ⇧⌘G, a la anterior. esc la cierra.

La búsqueda ignora mayúsculas y minúsculas en las letras sin tilde; «Ñ» y «ñ» se tratan como distintas.

## Abrir archivos

Hay varias formas de abrir un archivo:

- **⌘clic sobre una ruta o un nombre** en la salida: `src/app.swift`, `./datos.csv`, `Sources/App.swift:42` (salta a la línea 42) o un nombre suelto de la salida de `ls` como `Makefile` o `docs`. La ruta se busca desde la carpeta de la terminal y solo se subraya si existe. Una carpeta se abre en una pestaña de terminal nueva. Con ⌘ pulsado, el destino aparece al pasar el ratón.
- **⌃clic o clic derecho** sobre esa ruta: el menú ofrece «Abrir «nombre»» y «Copiar ruta».
- **⇧⌘O** (Buscar archivos en la carpeta): abre la barra lateral con el cursor en su buscador; escribe parte del nombre y ↵ lo abre.
- **`th archivo`** desde cualquier terminal; `th carpeta` abre una pestaña en esa carpeta.
- **⌘O**.
- **Doble clic** o ↵ en el explorador de la barra lateral; con **⌘clic** o ⌘↵, en otra pestaña.

Las rutas abiertas con ⌘clic desde la terminal van siempre en una pestaña aparte; las demás formas reutilizan la del último archivo sin editar. Si el archivo ya está abierto, se va a su pestaña. Arrastrar un archivo a la ventana no lo abre: pega su ruta en el comando, entrecomillada si hace falta.

**Vista Rápida:** la barra espaciadora en el explorador (o clic derecho → «Vista rápida») enseña el archivo seleccionado con la Vista Rápida de macOS, sin abrir otra app. Con ↑ y ↓ pasas al siguiente, y espacio o esc la cierran. En una carpeta, espacio la despliega o la pliega.

**Zoom:** la cabecera de todos los visores tiene −, el porcentaje y +. Al pulsar el porcentaje eliges uno concreto o vuelves al tamaño normal. También valen ⌘+, ⌘-, ⌘0 y pellizcar en el trackpad. El zoom del texto se recuerda para los siguientes archivos.

Qué se ve según el tipo:

| Tipo | Vista |
| --- | --- |
| Código y configuración (Swift, JS/TS, Python, Go, Rust, C, shell, YAML, TOML, INI, `.env`, Dockerfile, Makefile…) | Colores, números de línea, se edita y se guarda con ⌘S; ⌘F busca dentro |
| JSON | Valida al abrir y marca la línea del error; «Formatear» lo muestra indentado (en segundo plano si es grande) |
| Markdown | «Vista» lo muestra renderizado a todo el ancho de la ventana (títulos, listas y tareas ☐/☑, tablas con columnas alineadas, citas, código con colores, imágenes locales), «Fuente» lo edita y «Dividir» pone la fuente a la izquierda y la vista a la derecha, que se actualiza mientras escribes y se desplaza a la par. «Índice» lista los títulos y salta al que elijas. Un clic en una casilla ☐/☑ de la vista la marca o desmarca en el archivo (⌘Z lo deshace, ⌘S lo guarda). Los enlaces web se abren en el navegador; un enlace a otro archivo (`otro.md`, `../docs/uso.md#instalar`) lo abre en la misma pestaña, o salta a la suya si ya está abierto, y un enlace `#sección` lleva a ese título (⌘clic abre el archivo enlazado en otra pestaña); las imágenes remotas se muestran como `[imagen: texto]` |
| CSV y TSV | Tabla con cabecera fija; se ordena, se filtra y se edita; ⌘S guarda. Hay una celda activa: ← → ↑ ↓ y ⇥ / ⇧⇥ la mueven, ↵ o F2 (o doble clic) la editan, ⌘C la copia y ⌘V pega en ella lo copiado de una hoja de cálculo (varias filas y columnas). Más de 32 MB se abren solo para leer, con los primeros 32 MB |
| XLSX | Tabla por hoja, con las mismas teclas; se editan celdas, pero no se añaden ni quitan filas o columnas. ⌘S guarda. Solo cambian las celdas que tocaste: formatos, fórmulas y el resto del libro quedan como estaban, y Excel recalcula las fórmulas al abrirlo. Libros de más de 64 MB se abren solo para leer |
| SVG | Su código, con colores y editable; con Vista Rápida se ve como imagen |
| Imágenes, PDF, RTF, vídeo, audio, Word, PowerPoint y otros | Se abren con la app predeterminada de macOS, sin crear pestaña |
| Comprimidos (ZIP, TAR…) y discos (DMG, ISO) | Se muestran en Finder, porque abrirlos los descomprime o los monta |
| Programas, instaladores y alias de Finder | Se muestran en Finder: terminal-h nunca ejecuta un archivo |
| Archivos sin ninguna app que los abra | Un aviso con «Mostrar en Finder» |

La app predeterminada de cada tipo se elige en Finder: clic derecho en un archivo → Obtener información → Abrir con → Cambiar todo. Por ejemplo, para que los PDF se abran en Vista Previa y no en el navegador.

Clic derecho en la ruta de la cabecera del visor: «Copiar ruta», «Mostrar en Finder» y «Abrir con la app predeterminada».

Nada se guarda sin ⌘S, y al guardar el archivo se reemplaza de una vez (si el disco se llena a mitad, el original queda intacto). Si el archivo cambia en el disco mientras lo tienes abierto, se recarga solo (y si estabas al final, como en un log, sigue al final); si tú también lo cambiaste, te pregunta. Cerrar un archivo con cambios sin guardar pide confirmación.

Los archivos de texto de más de 50 MB se abren solo para leer, con sus primeros 2 MB. Cada archivo se guarda en su codificación: uno en Windows-1252 (como los CSV que exporta Excel en español) sigue en Windows-1252, y si escribes algo que no cabe en ella (un emoji, por ejemplo), pregunta antes de pasarlo a UTF-8 («Guardar en UTF-8»).

`ls` sale con colores: carpetas en azul, enlaces en cian y ejecutables en verde (terminal-h pone `CLICOLOR=1` y un `LSCOLORS` legible en fondo oscuro, salvo que tú ya los tengas definidos). `ls -F` añade además `/` a las carpetas y `*` a los ejecutables.

Para dar color a `cat` dentro de la propia terminal, instala [`bat`](https://github.com/sharkdp/bat) (`brew install bat`): la terminal no sabe qué tipo de archivo escupe `cat`.

## Editar archivos

El editor de código ajusta las líneas largas al ancho de la ventana, sin barra de desplazamiento lateral; los números de línea siguen contando líneas reales. ⌥Z lo activa o desactiva (se recuerda).

| Tecla | Qué hace |
| --- | --- |
| ⌥clic | Añade un cursor (otro ⌥clic sobre él lo quita) |
| ⌥⌘↑ / ⌥⌘↓ | Añade un cursor en la línea de arriba / abajo |
| ⌘D | Selecciona la palabra; repetido, añade la siguiente aparición |
| ⇧⌘L | Selecciona todas las apariciones |
| esc | Vuelve a un solo cursor |
| ⌘L | Selecciona la línea; repetido, añade la siguiente |
| ⇧⌘K | Borra las líneas tocadas por cada cursor |
| Clic o arrastre en los números de línea | Selecciona una línea o varias (⇧clic amplía) |
| ⇥ / ⇧⇥ | Con selección, sangra o quita sangría a las líneas; sin ella, ⇥ inserta la sangría del archivo (tabuladores o espacios, se detecta al abrir) |
| ↵ | Mantiene la sangría de la línea, y añade un nivel tras `{`, `[`, `(` o `:` |
| `(` `[` `{` `"` `'` | Escriben también el cierre; con texto seleccionado, lo envuelven. ⌫ entre un par vacío borra los dos |
| ⌘/ | Comenta o descomenta las líneas |
| ⌥↑ / ⌥↓ | Mueve las líneas arriba o abajo |
| ⇧⌥↑ / ⇧⌥↓ | Duplica las líneas arriba o abajo |
| ⌃G | Ir a una línea (`120` o `120:8` para línea y columna) |

Con varios cursores, escribir, borrar (⌫, ⌥⌫, ⌘⌫), las flechas (también con ⌥, ⌘ y ⇧) y ⇥ actúan en todos a la vez. ⌘C copia cada selección en una línea y ⌘V, si el texto tiene tantas líneas como cursores, pone una en cada uno. ⌘Z deshace cada pulsación de una vez en todos los cursores.

## La barra lateral

⌘B la muestra u oculta, o el botón de la derecha de la barra de pestañas. Tiene cuatro secciones (⌃⌘1…4):

- **Archivos**: el árbol de la carpeta de la terminal activa, que sigue tus `cd`. Al abrir una pestaña o cambiar de pestaña o de panel, vuelve a la carpeta de esa terminal aunque antes hayas subido o ido a otro sitio desde la barra; mientras sigas en la misma terminal, respeta donde la dejaste hasta tu próximo `cd`. Al abrir un archivo que está dentro de la carpeta mostrada, el árbol no se mueve y lo marca si está a la vista. Doble clic (o ↵) en una carpeta lleva la terminal a ella, o solo el explorador si la terminal está ocupada con un programa; en un archivo, lo abre. Con el foco en el árbol, espacio despliega o pliega una carpeta, escribir unas letras salta al nombre que empieza así y ⌘⌫ manda lo seleccionado a la papelera. El botón de terminal de arriba hace `cd` a la carpeta seleccionada (o a la del archivo seleccionado). El menú contextual copia la ruta o la inserta en el comando, y crea un archivo o una carpeta, renombra o mueve a la papelera (nunca borra del todo). Arrastrar un archivo a la terminal pega su ruta. Si la carpeta está en un repositorio de git, cada archivo cambiado lleva una letra de color: M modificado, A añadido, R renombrado, D borrado, U sin seguir y ! en conflicto; una carpeta con cambios dentro lleva un punto. Se actualiza al guardar y al hacer `git add` o `commit`. Cada archivo muestra su peso y cada carpeta el de todo su contenido; las carpetas se calculan en segundo plano, solo las visibles, cuatro a la vez, y al medir una ya quedan medidas sus subcarpetas, así que al desplegarla los pesos salen al momento. Mientras se mide una por primera vez sale «…»; al volver a una carpeta ya medida ves su último peso enseguida y se corrige solo si cambió. Si una tiene más de 400 000 elementos se muestra como mínimo («> 2 GB»). El buscador de arriba (⇧⌘O) encuentra archivos y carpetas por nombre en toda la carpeta, con búsqueda difusa que ignora tildes (`cfg uso` encuentra `docs/configuracion-uso.md`); ↑ ↓ eligen, ↵ abre y esc lo vacía; al vaciarlo, el árbol vuelve con las carpetas que tenías desplegadas. No entra en `.git`, `node_modules`, `.build` ni carpetas parecidas, ni en las ocultas si están ocultas. El botón del ojo muestra u oculta los archivos ocultos (se recuerda), y el del disco abre Inicio, Escritorio, Documentos, Descargas y los discos conectados.
- **Sistema**: uso de la CPU con su gráfica del último minuto y una barra por núcleo (agrupados en eficientes y rápidos), uso de la GPU y la memoria que ocupa, memoria y presión, discos, red (↓ recibido, ↑ enviado, por segundo) y batería. Al final, **Este Mac**: modelo, chip, memoria instalada, versión de macOS y cuánto lleva encendido. Se mide cada segundo, solo mientras la sección está a la vista.
- **Procesos**: en orden fijo, para que nada salte al refrescar: primero las apps y después los procesos sueltos, cada bloque por orden alfabético. Los procesos que viven dentro de un `.app` (Claude y sus «Claude Helper», por ejemplo) van bajo una fila con el icono de la app, la suma de CPU, memoria y red y cuántos procesos tiene; despliégala para verlos, también en orden alfabético. Un proceso que macOS no deja medir (de otro usuario o del sistema) muestra «—» en CPU y memoria en lugar de un cero. Junto al nombre, una etiqueta de color muestra el puerto en el que escucha (`:3000` si es TCP, `:5353/udp` si es UDP; `+2` si hay más, todos en la ayuda emergente). La columna «Red» da el tráfico recibido más enviado (se mide cada 5 s; vacía si no hay); CPU y memoria se ponen amarillas desde el 25 % o 1 GB y rojas desde el 70 % o 4 GB. Pulsa «Red», «CPU», «Memoria» o «PID» para ordenar por ellos y «Nombre» para volver al orden alfabético; la elección se recuerda. Con la barra estrecha se ocultan primero el PID y después la red. El filtro busca por nombre, PID o puerto (escribe `3000` para encontrar quién escucha en él). «En tus terminales» deja solo los procesos lanzados desde esta ventana y «Con puertos», solo los que escuchan en algún puerto. Terminar o forzar el cierre de un proceso, o «Terminar la app» sobre una fila de app, siempre pide confirmación.
- **Apps**: las aplicaciones instaladas con su versión y tamaño, y los paquetes de Homebrew. La lista se actualiza sola, en un segundo o dos, cuando instalas o desinstalas una app o un paquete (`brew install`, `brew uninstall`), y al volver a la sección.

Con la barra cerrada, o con la ventana minimizada o tapada, no se mide nada: no gasta CPU. Al volver, cada sección se pone al día con lo que cambió mientras tanto (archivos nuevos, apps instaladas).

## Temas

Hay cinco: Medianoche (el de siempre), Grafito, Océano, Brasa y Papel (claro). Cámbialo desde la paleta (⌘P, escribe «tema»: al moverte por la lista se ve el cambio al momento), desde **Ver › Tema** o con `"theme"` en `config.json`. Al elegirlo en la paleta o el menú, terminal-h escribe solo esa clave en tu `config.json` y deja el resto del archivo como estaba.

El texto seleccionado se marca con un color fuerte propio de cada tema y un solo color de letra, para que se lea aunque fuera gris o de color. Al copiarlo con ⌘C parpadea dos veces: así sabes que se copió. Vale en la terminal, el editor de comandos, el código y la vista de Markdown; en las tablas parpadea la fila.

## Barra de desplazamiento

La barra de la derecha aparece al desplazarte. Al acercar el ratón se ensancha y se puede arrastrar; un clic en el carril salta a ese punto.
