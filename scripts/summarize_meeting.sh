#!/usr/bin/env bash
set -euo pipefail

if [[ $# -lt 1 ]]; then
  echo "Uso: $0 <archivo_transcripcion.md> [modelo_agy]"
  echo "Ejemplo: $0 ~/Documents/LocalFlow/Meetings/2026-11-27_12-00_Google-Meet.md"
  exit 1
fi

INPUT_FILE="$1"
MODEL="${2:-}"
AGY_BIN="${AGY_BIN:-$HOME/.local/bin/agy}"

if [[ ! -f "$INPUT_FILE" ]]; then
  echo "Error: no existe el archivo $INPUT_FILE" >&2
  exit 1
fi

if [[ ! -x "$AGY_BIN" ]]; then
  echo "Error: no se encontró agy en $AGY_BIN" >&2
  exit 1
fi

PROMPT_CONTENT="$(cat <<'PROMPT'
Eres un asistente experto en actas y resúmenes de reuniones.
A partir de la siguiente transcripción, genera un resumen claro y estructurado en español usando Markdown con estas secciones:

## Resumen ejecutivo
(2-4 frases directas con el objetivo y resultado principal)

## Puntos clave discutidos
- Bullets concisos agrupados por tema

## Decisiones tomadas
- Acuerdos concretos (si aplica)

## Action items / Próximos pasos
- [ ] Tarea concreta — Responsable y plazo (si se mencionan)

---
Transcripción:
PROMPT
)
$(cat "$INPUT_FILE")"

ARGS=(--disable-slash-commands --output-format text)
if [[ -n "$MODEL" ]]; then
  ARGS+=(--model "$MODEL")
fi
ARGS+=("--print=$PROMPT_CONTENT")

"$AGY_BIN" "${ARGS[@]}"
