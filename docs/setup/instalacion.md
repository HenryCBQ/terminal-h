# Instalación

terminal-h se instala compilándola en el propio Mac. Es gratis: no hace falta cuenta de desarrollador de Apple, y como la app se compila localmente, macOS no la pone en cuarentena.

## Requisitos

- Mac con Apple Silicon y macOS 14 o superior.
- **Xcode**, desde la App Store (unos 3 GB). Después, una sola vez:

  ```bash
  sudo xcode-select --switch /Applications/Xcode.app
  ```

  ```bash
  sudo xcodebuild -license accept
  ```

- [Homebrew](https://brew.sh).

El instalador descarga lo demás: **Zig**, que solo se usa para compilar el motor.

## Instalar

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

## Certificado propio

No tienes que hacer nada: `install.sh` lo crea la primera vez. Es un certificado de firma de código autofirmado llamado «terminal-h firma local», guardado en tu llavero de inicio de sesión; es gratis, no necesita cuenta de Apple y dura 10 años.

Para qué sirve: con firma ad hoc, cada compilación es una app «nueva» para macOS y vuelve a pedir los permisos (carpetas, accesibilidad…). Firmada con el certificado, macOS la reconoce como la misma y los recuerda.

- La primera firma puede preguntar si `codesign` puede usar la clave del llavero: elige «Permitir siempre».
- Cada Mac tiene su propio certificado: el segundo Mac lo crea en su primer `./install.sh`.
- `make cert` hace solo este paso, sin compilar (por ejemplo, para crearlo antes de `make app`).
- `TERMINAL_H_SKIP_CERT=1 ./install.sh` instala sin crearlo; la app se firma ad hoc.
- Para quitarlo: abre **Acceso a Llaveros**, busca «terminal-h firma local» y bórralo (el certificado y su clave).

## Actualizar

```bash
git pull && ./install.sh
```

## Problemas comunes

| Síntoma                                         | Causa y solución                                                                                     |
| ----------------------------------------------- | ---------------------------------------------------------------------------------------------------- |
| Zig falla con `hash mismatch`                    | El motor se está compilando en un disco HFS+/exFAT. Usa el valor por defecto (`~/.cache/terminal-h`) o apunta `TERMINAL_H_BUILD_DIR` a un disco APFS |
| No puedo escribir tildes ni ñ                   | `optionAsMeta` está en `true` en `config.json`. Ponlo en `false` y pulsa ⇧⌘R                        |
| No veo bloques de comandos                      | Hace falta `shellIntegration: true` y zsh, fish o bash de Homebrew; el `/bin/bash` de macOS no tiene integración. Ver [bloques.md](../bloques.md) |
| Sale «Last login…» al abrir                     | Es del sistema, no de la app. Para quitarlo: `touch ~/.hushlogin`                                    |
