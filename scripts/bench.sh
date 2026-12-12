#!/bin/zsh
set -euo pipefail
zmodload zsh/datetime

ROOT="${0:A:h:h}"
APP="$ROOT/build/terminal-h.app"
BIN="$APP/Contents/MacOS/TerminalH"
RUNS="${BENCH_RUNS:-3}"
CACHE="${TERMINAL_H_BUILD_DIR:-$HOME/.cache/terminal-h}/bench"
SAMPLE="$CACHE/sample-25mb.txt"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/terminal-h-bench.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT

[[ -x "$BIN" ]] || { echo "✗ Falta $APP: ejecuta make app"; exit 1; }
mkdir -p "$CACHE"
if [[ ! -s "$SAMPLE" ]]; then
  echo "▸ Generando archivo de prueba de 25 MB…"
  python3 -I - "$SAMPLE" <<'PY'
import sys
lines, size, i = [], 0, 0
while size < 25 * 1024 * 1024:
    color = 31 + i % 7
    line = f"\x1b[{color}m{i:07d}\x1b[0m línea con acentos ñ ü é, emoji 🚀 y CJK 日本語 " + "x" * (i % 60)
    lines.append(line)
    size += len(line.encode()) + 1
    i += 1
open(sys.argv[1], "w").write("\n".join(lines) + "\n")
PY
fi

cat > "$WORK/bench.zsh" <<EOF
#!/bin/zsh
zmodload zsh/datetime
print -r -- \$EPOCHREALTIME > "$WORK/started"
sleep 2
print -r -- ready > "$WORK/idle"
sleep 1
start=\$EPOCHREALTIME
cat "$SAMPLE"
print -r -- \$(( EPOCHREALTIME - start )) > "$WORK/cat"
sleep 1.5
EOF
chmod +x "$WORK/bench.zsh"
print -r -- "{\"shell\": \"$WORK/bench.zsh\", \"shellIntegration\": false}" > "$WORK/config.json"

footprint_of() {
  footprint -p "$1" 2>/dev/null | awk -v key="$2" '$0 ~ key { print $(NF-1), $NF; exit }'
}

typeset -a starts idles peaks cats
for run in {1..$RUNS}; do
  rm -f "$WORK"/{started,idle,cat}
  launched=$EPOCHREALTIME
  TERMINAL_H_CONFIG_DIR="$WORK" "$BIN" >/dev/null 2>&1 &
  pid=$!
  while [[ ! -f "$WORK/idle" ]]; do sleep 0.05; done
  idle=$(footprint_of $pid "phys_footprint:")
  while [[ ! -f "$WORK/cat" ]]; do sleep 0.05; done
  peak=$(footprint_of $pid "phys_footprint_peak:")
  wait $pid 2>/dev/null || true
  startup=$(( ($(<"$WORK/started") - launched) * 1000 ))
  starts+=$(printf "%.0f" $startup)
  idles+="$idle"
  peaks+="$peak"
  cats+=$(printf "%.2f" $(<"$WORK/cat"))
  echo "  ejecución $run: arranque ${starts[-1]} ms · reposo $idle · pico $peak · cat ${cats[-1]} s"
done

median() { print -l -- "$@" | sort -n | sed -n "$(( ($# + 1) / 2 ))p"; }
echo "✓ Mediana de $RUNS: arranque $(median $starts) ms · reposo $(median $idles) · pico $(median $peaks) · cat de 25 MB $(median $cats) s · app $(du -sh "$APP" | cut -f1)"
