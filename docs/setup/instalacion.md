# Instalación

Hay tres formas de instalar terminal-h. Todas son gratis y ninguna necesita cuenta de desarrollador de Apple.

| Forma                            | Necesita                                  | Para qué                                  |
| -------------------------------- | ----------------------------------------- | ----------------------------------------- |
| [Un comando](#un-comando)        | Mac con Apple Silicon y macOS 14 o superior | Lo normal: instalar y actualizar          |
| [El `.dmg`](#el-dmg)             | Lo mismo                                  | Si prefieres descargar a mano             |
| [Desde el código](#desde-el-código) | Además, Xcode y Homebrew               | Para desarrollar o probar cambios propios |

## Un comando

Abre la app **Terminal** del Mac, pega esto y pulsa ↵:

```bash
curl -fsSL https://raw.githubusercontent.com/HenryCBQ/terminal-h/main/get.sh | sh
```

Qué hace [`get.sh`](../../get.sh):

1. Comprueba que el Mac tiene Apple Silicon y macOS 14 o superior.
2. Busca la última versión publicada en [Releases](https://github.com/HenryCBQ/terminal-h/releases) y descarga su `.dmg`.
3. Comprueba la firma de la app y la copia a `/Applications` (o a `~/Applications` si no hay permiso).
4. Crea el comando `th` en `~/.local/bin`.
5. Borra lo descargado y abre la app. Si ya estaba abierta no la cierra: reiníciala tú.

Para **actualizar**, ejecuta el mismo comando. Para instalar una versión concreta:

```bash
curl -fsSL https://raw.githubusercontent.com/HenryCBQ/terminal-h/main/get.sh | TERMINAL_H_VERSION=0.1.0 sh
```

Lo que descarga `curl` no queda marcado como «descargado de internet», así que macOS no muestra ningún aviso.

## El `.dmg`

Descarga `terminal-h-<versión>.dmg` desde [Releases](https://github.com/HenryCBQ/terminal-h/releases/latest), ábrelo y arrastra terminal-h a Aplicaciones.

La app está firmada, pero no notarizada: eso exige la cuenta de pago de Apple. Por eso, la primera vez que la abres macOS dice que no puede verificar al desarrollador. Para abrirla:

1. Intenta abrirla una vez y cierra el aviso.
2. Abre **Ajustes del Sistema › Privacidad y seguridad**, baja hasta el mensaje sobre terminal-h y pulsa **Abrir de todos modos**.

Solo hace falta una vez por Mac. Alternativa desde la terminal: `xattr -dr com.apple.quarantine /Applications/terminal-h.app`.

## Desde el código

Requisitos:

- Mac con Apple Silicon y macOS 14 o superior.
- **Xcode**, desde la App Store (unos 3 GB). Después, una sola vez:

  ```bash
  sudo xcode-select --switch /Applications/Xcode.app
  ```

  ```bash
  sudo xcodebuild -license accept
  ```

- [Homebrew](https://brew.sh). El instalador descarga lo demás: **Zig**, que solo se usa para compilar el motor.

```bash
git clone https://github.com/HenryCBQ/terminal-h.git && cd terminal-h && ./install.sh
```

Qué hace `install.sh`:

1. Comprueba Xcode y Zig, e instala Zig si falta.
2. Compila libghostty-vt si no existe o si cambió la versión fijada (alrededor de un minuto, solo la primera vez). Lo compila en `~/.cache/terminal-h` y, al terminar, borra el código descargado (más de 1 GB); solo queda la librería en `vendor/`.
3. Crea tu certificado de firma propio si todavía no existe (ver abajo). Si ya existe, no lo toca.
4. Compila la app en modo release y la firma con ese certificado (si no se pudo crear, con firma ad hoc).
5. La copia a `/Applications` (o a `~/Applications` si no hay permiso) y crea el comando `th` en `~/.local/bin`.
6. Borra la copia de compilación (`build/`) y las carpetas temporales que deja Swift.
7. La abre. Si ya estaba abierta no la cierra: reiníciala tú cuando te venga bien.

Para actualizar: `git pull && ./install.sh`.

## Certificado de firma

La app se firma con un certificado autofirmado, «terminal-h firma local». Es gratis, no necesita cuenta de Apple y dura 10 años.

Para qué sirve: con firma ad hoc, cada versión es una app «nueva» para macOS y vuelve a pedir los permisos (carpetas, accesibilidad…). Firmada siempre con el mismo certificado, macOS la reconoce como la misma app y los recuerda.

- **Las versiones publicadas** (comando único y `.dmg`) se firman todas con el mismo certificado. Su clave está guardada cifrada en los *secrets* del repositorio en GitHub; nunca aparece en el código ni en los registros. No tienes que hacer nada.
- **Al compilar desde el código**, `install.sh` crea el certificado en tu llavero la primera vez. Si es otro certificado distinto del de las versiones publicadas, al pasar de una forma de instalar a la otra macOS pide los permisos una vez más.
- En el Mac desde el que publicas versiones, `scripts/make-signing-cert.sh --for-releases` crea el certificado, lo guarda en los *secrets* de GitHub y lo pone también en tu llavero, para que lo que compilas y lo que publicas compartan permisos ([desarrollo.md](desarrollo.md#publicar-una-versión)).
- La primera firma puede preguntar si `codesign` puede usar la clave del llavero: elige «Permitir siempre».
- `make cert` crea solo el certificado local, sin compilar.
- `TERMINAL_H_SKIP_CERT=1 ./install.sh` instala sin crearlo; la app se firma ad hoc.
- Para quitarlo: abre **Acceso a Llaveros**, busca «terminal-h firma local» y bórralo (el certificado y su clave).

## Problemas comunes

| Síntoma                                         | Causa y solución                                                                                     |
| ----------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| Zig falla con `hash mismatch`                    | El motor se está compilando en un disco HFS+/exFAT. Usa el valor por defecto (`~/.cache/terminal-h`) o apunta `TERMINAL_H_BUILD_DIR` a un disco APFS |
| `curl … get.sh` dice «Todavía no hay ninguna versión publicada» | Aún no se ha publicado ninguna versión en Releases. Instala desde el código mientras tanto |
| macOS dice que no puede verificar al desarrollador | Instalaste desde el `.dmg`. Ver [El `.dmg`](#el-dmg), o instala con el comando único |
| No puedo escribir tildes ni ñ                   | `optionAsMeta` está en `true` en `config.json`. Ponlo en `false` y pulsa ⇧⌘R                        |
| No veo bloques de comandos                      | Hace falta `shellIntegration: true` y zsh, fish o bash de Homebrew; el `/bin/bash` de macOS no tiene integración. Ver [bloques.md](../bloques.md) |
| Sale «Last login…» al abrir                     | Es del sistema, no de la app. Para quitarlo: `touch ~/.hushlogin`                                    |
