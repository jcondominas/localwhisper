#!/usr/bin/env bash
set -euo pipefail

if [[ "$(uname -m)" != "arm64" ]]; then
  echo "Error: Cohere Transcribe 2.0 (MLX) requiere un Mac con Apple Silicon (M1/M2/M3/M4)."
  echo "En Macs Intel, usa el motor Whisper (whisper.cpp) en Ajustes → Motor IA."
  exit 1
fi

export PATH="/opt/homebrew/bin:/usr/local/bin:$HOME/.local/bin:$HOME/.cargo/bin:$PATH"

APP_SUPPORT_DIR="$HOME/Library/Application Support/LocalFlow"
VENV_DIR="$APP_SUPPORT_DIR/mlx-venv"
# Zipball from GitHub avoids requiring `git` or Xcode Command Line Tools on fresh Macs
MLX_AUDIO_SPEC="mlx-audio @ https://github.com/Blaizzy/mlx-audio/archive/refs/heads/main.zip"

mkdir -p "$APP_SUPPORT_DIR"

echo "==> Preparando entorno Python MLX en: $VENV_DIR"

find_uv() {
  for candidate in "$(command -v uv 2>/dev/null || true)" \
    "/opt/homebrew/bin/uv" \
    "/usr/local/bin/uv" \
    "$HOME/.local/bin/uv" \
    "$HOME/.cargo/bin/uv"; do
    if [[ -n "$candidate" && -x "$candidate" ]]; then
      echo "$candidate"
      return 0
    fi
  done
  return 1
}

UV_BIN="$(find_uv || true)"

# Si no hay uv, instálalo automáticamente (funciona incluso sin Homebrew ni Xcode)
if [[ -z "$UV_BIN" ]]; then
  if command -v brew >/dev/null 2>&1; then
    echo "==> Instalando uv vía Homebrew..."
    brew install uv || true
    UV_BIN="$(find_uv || true)"
  fi
fi

if [[ -z "$UV_BIN" ]]; then
  echo "==> Descargando uv (gestor ligero de Python 3.11, sin Homebrew ni Xcode)..."
  curl -LsSf https://astral.sh/uv/install.sh | env UV_NO_MODIFY_PATH=1 sh
  UV_BIN="$(find_uv || true)"
fi

if [[ -n "$UV_BIN" ]]; then
  echo "==> Usando uv ($UV_BIN)..."
  if [[ ! -x "$VENV_DIR/bin/python" ]]; then
    "$UV_BIN" venv --python 3.11 "$VENV_DIR" || "$UV_BIN" venv "$VENV_DIR"
  fi
  echo "==> Instalando mlx-audio (con soporte Cohere Transcribe 2.0)..."
  "$UV_BIN" pip install --python "$VENV_DIR/bin/python" --upgrade "$MLX_AUDIO_SPEC" soundfile numpy
else
  # Buscar Python >= 3.10 (el python3 de Xcode CLT en macOS es 3.9 y no soporta mlx-audio)
  PYTHON_BIN=""
  for py in python3.12 python3.11 python3.10 python3; do
    if command -v "$py" >/dev/null 2>&1; then
      if "$py" -c 'import sys; raise SystemExit(0 if sys.version_info >= (3, 10) else 1)' 2>/dev/null; then
        PYTHON_BIN="$(command -v "$py")"
        break
      fi
    fi
  done

  if [[ -z "$PYTHON_BIN" ]]; then
    echo "Error: se necesita uv o Python >= 3.10 (el python3 del sistema es antiguo)."
    echo "Instala uv con: brew install uv"
    exit 1
  fi

  echo "==> Usando $PYTHON_BIN..."
  if [[ ! -x "$VENV_DIR/bin/python" ]]; then
    "$PYTHON_BIN" -m venv "$VENV_DIR"
  fi
  "$VENV_DIR/bin/python" -m pip install --upgrade pip
  "$VENV_DIR/bin/python" -m pip install --upgrade "$MLX_AUDIO_SPEC" soundfile numpy
fi

echo "==> Verificando instalación de mlx-audio..."
"$VENV_DIR/bin/python" -c "import mlx_audio; from mlx_audio.stt import load; print('OK mlx-audio listo')"

if [[ -n "${1:-}" ]]; then
  MODEL_ID="$1"
  echo "==> Pre-descargando modelo MLX: $MODEL_ID ..."
  "$VENV_DIR/bin/python" -c "from mlx_audio.stt import load; load('$MODEL_ID'); print('OK modelo descargado')"
fi

echo "==> Entorno Cohere Transcribe 2.0 (MLX) listo."
