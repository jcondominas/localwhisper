#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
APP_NAME="LocalFlow"
APP_BUNDLE="$ROOT_DIR/build/${APP_NAME}.app"
DMG_FINAL="$ROOT_DIR/build/${APP_NAME}.dmg"

if [[ "${1:-}" != "--skip-build" ]]; then
  "$SCRIPT_DIR/build_app.sh"
fi

if [[ ! -d "$APP_BUNDLE" ]]; then
  echo "Error: no se encontró $APP_BUNDLE"
  exit 1
fi

TMP_DIR="$(mktemp -d)"
STAGING_DIR="$TMP_DIR/staging"
RW_DMG="$TMP_DIR/${APP_NAME}_rw.dmg"
MOUNT_POINT=""

cleanup() {
  if [[ -n "$MOUNT_POINT" && -d "$MOUNT_POINT" ]]; then
    hdiutil detach "$MOUNT_POINT" -quiet 2>/dev/null || hdiutil detach "$MOUNT_POINT" -force -quiet 2>/dev/null || true
  fi
  rm -rf "$TMP_DIR"
}
trap cleanup EXIT

mkdir -p "$STAGING_DIR"

echo "==> Preparando contenido del instalador DMG..."
ditto "$APP_BUNDLE" "$STAGING_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGING_DIR/Applications"

rm -f "$DMG_FINAL"

echo "==> Creando imagen DMG temporal..."
hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDRW \
  -fs HFS+ \
  "$RW_DMG" >/dev/null

# Montar y configurar la vista de iconos (LocalFlow.app a la izquierda, Applications a la derecha)
ATTACH_OUT="$(hdiutil attach -readwrite -noverify -noautoopen "$RW_DMG")"
MOUNT_POINT="$(echo "$ATTACH_OUT" | awk -F'\t' '/\/Volumes\//{print $NF; exit}')"

if [[ -n "$MOUNT_POINT" && -d "$MOUNT_POINT" ]]; then
  VOL_NAME="$(basename "$MOUNT_POINT")"
  # Intento best-effort de maquetar la ventana del Finder (no falla si corre headless)
  osascript >/dev/null 2>&1 <<EOF || true
tell application "Finder"
  tell disk "$VOL_NAME"
    open
    set current view of container window to icon view
    set toolbar visible of container window to false
    set statusbar visible of container window to false
    set the bounds of container window to {300, 200, 840, 560}
    set viewOptions to the icon view options of container window
    set arrangement of viewOptions to not arranged
    set icon size of viewOptions to 112
    set position of item "${APP_NAME}.app" of container window to {145, 165}
    set position of item "Applications" of container window to {395, 165}
    close
    open
    update without registering applications
    delay 1
    close
  end tell
end tell
EOF
  sync
  hdiutil detach "$MOUNT_POINT" -quiet || hdiutil detach "$MOUNT_POINT" -force -quiet
  MOUNT_POINT=""
fi

echo "==> Comprimiendo $DMG_FINAL ..."
hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG_FINAL" >/dev/null

SIZE_HUMAN="$(du -h "$DMG_FINAL" | awk '{print $1}')"
echo ""
echo "OK! Instalador DMG creado ($SIZE_HUMAN):"
echo "  $DMG_FINAL"
echo ""
echo "Instrucciones para tu compañero:"
echo "  1. Abre LocalFlow.dmg y arrastra LocalFlow.app a Applications."
echo "  2. Abre LocalFlow (la primera vez: Ajustes del Sistema → Privacidad y seguridad → Abrir de todos modos)."
echo "  3. En la pantalla de Inicio, pulsa 'Instalar Cohere Nano (1 clic)' y concede permisos de Micrófono y Accesibilidad."
