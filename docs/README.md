# Documentación de terminal-h

Documentación para personas. Las reglas para agentes de código están en [`AGENTS.md`](../AGENTS.md) y [`.agents/`](../.agents/README.md), en inglés.

| Documento                                        | Contenido                                                                      |
| ------------------------------------------------ | ------------------------------------------------------------------------------ |
| [Arquitectura](arquitectura.md)                  | Los nueve módulos, una terminal por dentro, cómo fluye una acción y las carpetas del repositorio |
| [Instalación](setup/instalacion.md)              | Cómo instalarla gratis en cualquier Mac y qué hacer si algo falla              |
| [Desarrollo](setup/desarrollo.md)                | Comandos `make`, cómo añadir una acción y snippets                             |
| [Uso diario](uso.md)                             | Pestañas, editor de comandos, buscar, abrir archivos, barra lateral y temas    |
| [Bloques de comandos](bloques.md)                | Qué muestra cada bloque, cómo seleccionarlo, recorrerlo y copiarlo             |
| [Configuración](configuracion.md)                | Cada opción de `config.json` y `snippets.json`                                 |
| [Motor de terminal](motor-terminal.md)           | Por qué libghostty-vt: alternativas, medidas y la migración desde GhosttyKit |
| [Plan por fases](plan-por-fases.md)              | Auditoría de bugs, rendimiento y arquitectura, y el orden de lo que falta     |

## Hoja de ruta

El detalle y el porqué de cada fase están en [plan-por-fases.md](plan-por-fases.md).

| Fase | Qué | Estado |
| --- | --- | --- |
| — | Motor propio sobre libghostty-vt, pestañas, paneles, paleta con snippets | Hecho |
| — | Bloques de comandos | Hecho |
| A | Arreglos: historial, PTY (zombis, bloqueos al pegar), recarga de config, salida sincronizada, `make bench` | Hecho |
| B | Arquitectura: sesión separada de la vista, paneles genéricos, barra lateral, módulos nuevos | Hecho |
| C | Identidad visual: temas, barra de pestañas y de estado; buscar en la salida (⌘F) | Hecho |
| D | Visor de archivos: código con colores, JSON, config, Markdown, CSV y XLSX | Hecho |
| E | Barra lateral: explorador, salud del sistema, procesos e inventario de apps | Hecho |
| F | Editor de la línea de comandos e historial de comandos | Hecho |
| — | Auditoría completa (seguridad, datos, rapidez), certificado de firma propio, enlaces Markdown, prompt en bash y fish, puertos UDP, git en el explorador, edición de XLSX | Hecho |
| — | Comodidad tras el primer uso diario: varios cursores y ajuste de línea en el editor, buscador de archivos, pesos de carpetas más rápidos, `ls` con colores y nombres que se abren con ⌘clic, editor de comandos con desplazamiento, ⌘F en visores, pestañas que se desplazan cuando no caben y arreglos de pegado y deshacer | Hecho |
| G | Perfiles para Claude, Antigravity y opencode; notificaciones; restaurar sesión | Pendiente |
