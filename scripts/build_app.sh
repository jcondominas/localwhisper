#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_NAME="LocalFlow"
APP_BUNDLE="$ROOT_DIR/build/${APP_NAME}.app"

cd "$ROOT_DIR"

echo "==> Compilando $APP_NAME (release)..."
swift build --disable-sandbox -c release

BIN_PATH="$ROOT_DIR/.build/release/$APP_NAME"
if [[ ! -x "$BIN_PATH" ]]; then
  echo "Error: no se encontró el binario compilado en $BIN_PATH"
  exit 1
fi

echo "==> Empaquetando $APP_BUNDLE ..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"

cp "$BIN_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
chmod +x "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

# Bundle Cohere Transcribe 2.0 MLX server & installer scripts inside Resources
cp "$SCRIPT_DIR/cohere_mlx_server.py" "$APP_BUNDLE/Contents/Resources/cohere_mlx_server.py"
cp "$SCRIPT_DIR/install_cohere_mlx.sh" "$APP_BUNDLE/Contents/Resources/install_cohere_mlx.sh"
chmod +x "$APP_BUNDLE/Contents/Resources/cohere_mlx_server.py" "$APP_BUNDLE/Contents/Resources/install_cohere_mlx.sh"

echo "==> Generando icono de app (AppIcon.icns)..."
swift "$SCRIPT_DIR/generate_icon.swift" "$APP_BUNDLE/Contents/Resources/AppIcon.icns"

cat > "$APP_BUNDLE/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>es</string>
    <key>CFBundleExecutable</key>
    <string>LocalFlow</string>
    <key>CFBundleIdentifier</key>
    <string>com.localflow.app</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>LocalFlow</string>
    <key>CFBundleDisplayName</key>
    <string>LocalFlow</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>1.2.0</string>
    <key>CFBundleVersion</key>
    <string>3</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>LSUIElement</key>
    <false/>
    <key>NSMicrophoneUsageDescription</key>
    <string>LocalFlow necesita acceso al micrófono para el dictado con la tecla Fn y para grabar tu voz en reuniones.</string>
    <key>NSScreenCaptureUsageDescription</key>
    <string>LocalFlow usa la grabación de audio del sistema para transcribir también a los demás participantes en reuniones de Slack, Google Meet o Zoom.</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

SIGN_ID="${SIGN_IDENTITY:-}"
if [[ -z "$SIGN_ID" ]]; then
  SIGN_ID="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/LocalFlow Dev/{print $2; exit}' || true)"
fi

if [[ -n "$SIGN_ID" ]]; then
  echo "==> Firmando app con certificado persistente ($SIGN_ID)..."
  codesign --force --deep --sign "$SIGN_ID" --identifier com.localflow.app "$APP_BUNDLE"
else
  echo "==> Firmando app localmente (ad-hoc)..."
  codesign --force --deep --sign - --identifier com.localflow.app "$APP_BUNDLE"
fi

echo ""
echo "OK! App creada en:"
echo "  $APP_BUNDLE"
echo ""
echo "Para abrirla:"
echo "  open \"$APP_BUNDLE\""
echo "O instalarla en Aplicaciones:"
echo "  cp -R \"$APP_BUNDLE\" /Applications/"
