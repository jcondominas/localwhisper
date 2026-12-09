#!/usr/bin/env bash
set -euo pipefail

MODEL_NAME="${1:-ggml-large-v3-turbo-q5_0.bin}"
MODELS_DIR="$HOME/Library/Application Support/LocalFlow/models"
DEST="$MODELS_DIR/$MODEL_NAME"
URL="https://huggingface.co/ggerganov/whisper.cpp/resolve/main/$MODEL_NAME"

mkdir -p "$MODELS_DIR"

if [[ -f "$DEST" ]]; then
  echo "El modelo ya existe en: $DEST"
  exit 0
fi

echo "Descargando $MODEL_NAME (~574 MB) en $DEST ..."
curl -L --fail --progress-bar -o "${DEST}.part" "$URL"
mv "${DEST}.part" "$DEST"
echo "Listo: $DEST"
