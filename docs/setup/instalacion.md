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
git clone <tu-repo> terminal-h && cd terminal-h && ./install.sh
```

Qué hace `install.sh`:

1. Comprueba Xcode y Zig, e instala Zig si falta.
2. Compila libghostty-vt si no existe o si cambió la versión fijada (alrededor de un minuto, solo la primera vez). Lo compila en `~/.cache/terminal-h`.
3. Compila la app en modo release y la firma localmente: con tu certificado propio si lo creaste con `make cert`, y si no, con firma ad hoc.
4. La copia a `/Applications` (o a `~/Applications` si no hay permiso) y crea el comando `th` en `~/.local/bin`.
5. La abre. Si ya estaba abierta no la cierra: reiníciala tú cuando te venga bien.

## Certificado propio (recomendado)

```bash
make cert
```

Crea una vez, en tu llavero de inicio de sesión, un certificado de firma de código autofirmado llamado «terminal-h firma local» (gratis, sin cuenta de Apple; dura 10 años). A partir de ahí `install.sh` firma siempre con él, y macOS reconoce la app como la misma después de cada compilación: los permisos que le diste (carpetas, accesibilidad, etc.) no se vuelven a pedir. La primera firma puede preguntar si `codesign` puede usar la clave: elige «Permitir siempre». En el segundo Mac, ejecútalo también allí.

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
