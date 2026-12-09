#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

echo "============================================"
echo "  LocalFlow — Instalación automática (macOS)"
echo "============================================"
echo ""

# 1. Comprobar Xcode Command Line Tools (swift)
if ! command -v swift >/dev/null 2>&1; then
  echo "Error: necesitas Xcode Command Line Tools para compilar Swift."
  echo "Instálalas con: xcode-select --install"
  exit 1
fi

# 2. Comprobar Homebrew
if ! command -v brew >/dev/null 2>&1; then
  echo "Error: Homebrew no está instalado."
  echo "Instálalo desde https://brew.sh y vuelve a ejecutar este script."
  exit 1
fi

# 3. Instalar whisper-cpp (y uv en Apple Silicon para Cohere MLX) si faltan
if ! command -v whisper-server >/dev/null 2>&1; then
  echo "==> Instalando whisper-cpp..."
  brew install whisper-cpp
else
  echo "==> whisper-cpp ya está instalado."
fi

IS_APPLE_SILICON=false
if [[ "$(uname -m)" == "arm64" ]]; then
  IS_APPLE_SILICON=true
  if ! command -v uv >/dev/null 2>&1; then
    echo "==> Instalando uv (para entorno Python MLX de Cohere Transcribe 2.0)..."
    brew install uv
  else
    echo "==> uv ya está instalado."
  fi
fi

# 4. Instalar entorno MLX + pre-descargar Cohere Transcribe 2.0 Nano (~560 MB) en Apple Silicon
if [[ "$IS_APPLE_SILICON" == "true" ]]; then
  echo ""
  echo "==> Configurando Cohere Transcribe 2.0 Nano (MLX)..."
  "$SCRIPT_DIR/install_cohere_mlx.sh" "mlx-community/cohere-transcribe-2.0-nano-8bit"
fi

# 5. Descargar modelo Whisper local (~574 MB) como respaldo (Catalán / 100+ idiomas)
echo ""
echo "==> Comprobando modelo Whisper (ggml-large-v3-turbo-q5_0.bin)..."
"$SCRIPT_DIR/download_model.sh"

# 6. Compilar y empaquetar LocalFlow.app
echo ""
"$SCRIPT_DIR/build_app.sh"

# 7. Instalar en /Applications y abrir
echo ""
echo "==> Instalando LocalFlow.app en /Applications/..."
pkill LocalFlow 2>/dev/null || true
sleep 1
rm -rf /Applications/LocalFlow.app
cp -R "$ROOT_DIR/build/LocalFlow.app" /Applications/LocalFlow.app

echo "==> Abriendo LocalFlow..."
open /Applications/LocalFlow.app

echo ""
echo "============================================"
echo "  ¡Instalación completada!"
echo "============================================"
if [[ "$IS_APPLE_SILICON" == "true" ]]; then
  echo "Motor activo por defecto: Cohere Transcribe 2.0 Nano (MLX)"
  echo "Respaldo instalado: Whisper large-v3-turbo (Metal, 100+ idiomas incl. Catalán)"
else
  echo "Motor activo por defecto: Whisper large-v3-turbo"
fi
echo ""
echo "Siguiente paso (solo la primera vez):"
echo "  1. Haz clic en el icono de onda de LocalFlow en la barra superior."
echo "  2. Activa los permisos de Micrófono, Accesibilidad y Grabación de pantalla."
echo "  3. En Ajustes del Sistema → Teclado, pon 'Al pulsar 🌐' en 'No hacer nada'."
echo "  4. (Opcional) Si quieres el modelo grande Cohere 2.0 (2.57 GB), selecciónalo"
echo "     en Ajustes → Motor IA y se descargará automáticamente."
echo ""
