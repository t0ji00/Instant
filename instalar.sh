#!/bin/bash
# Firma la app ya compilada con «Mi certificado», comprueba la firma, la copia a /Applications y la abre. Si ya hay una versión abierta, la cierra antes con orden.
# El historial, los ajustes y los permisos no se tocan: están fuera de la app y dependen de la misma firma.
# macOS pide la contraseña del llavero al firmar: tiene que haber una persona delante. No compila.
#
#   ./build.sh && ./instalar.sh
#
# Para probar este script sin llavero ni instalar: ADHOC=1 DESTINO=/otra/carpeta NOABRIR=1 ./instalar.sh
set -euo pipefail
cd "$(dirname "$0")"

ORIGEN="$(pwd)/.build/Instant.app"; ID=es.instant.app; FIRMA="Mi certificado"
DESTINO="${DESTINO:-/Applications}"; FINAL="$DESTINO/Instant.app"
mal() { echo "Error: $*" >&2; exit 1; }
id_de() { /usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$1/Contents/Info.plist" 2>/dev/null || true; }

# Todo lo que puede fallar se mira antes de pedir la contraseña.
[ -d "$ORIGEN" ] || mal "no hay app compilada. Ejecuta antes ./build.sh."
codesign --verify --strict "$ORIGEN" || mal "la app compilada está dañada. Ejecuta antes ./build.sh."
[ "$(id_de "$ORIGEN")" = "$ID" ] || mal "la app compilada no es Instant."
[ -d "$DESTINO" ] && [ -w "$DESTINO" ] || mal "no puedo escribir en $DESTINO."
if [ -e "$FINAL" ] || [ -L "$FINAL" ]; then
  [ "$(id_de "$FINAL")" = "$ID" ] || mal "en $FINAL hay otra app. No la toco."
fi

PASO="$(mktemp -d "${TMPDIR:-/tmp}/instant-instalar.XXXXXX")"; NUEVA="$DESTINO/.Instant-nueva-$$.app"
trap 'rm -rf "$PASO" "$NUEVA"' EXIT
APP="$PASO/Instant.app"; ditto "$ORIGEN" "$APP"

if [ -n "${ADHOC:-}" ]; then
  codesign --force --options runtime --entitlements Instant.entitlements -s - "$APP"
else
  KC="$HOME/Library/Keychains/login.keychain-db"
  HASH="$(security find-certificate -c "$FIRMA" -Z "$KC" 2>/dev/null | awk '/SHA-1/{print $NF; exit}')"
  [ -n "$HASH" ] || mal "no encuentro «$FIRMA» en el llavero de inicio de sesión. No se ha instalado nada."
  echo "Firmando con «$FIRMA»: macOS pedirá confirmación. Escribe tu contraseña y pulsa «Permitir» (no «Permitir siempre»)…"
  codesign --force --options runtime --entitlements Instant.entitlements --keychain "$KC" -s "$HASH" "$APP" || mal "la firma se canceló o falló. No se ha instalado nada."
fi

comprobar() {
  codesign --verify --strict "$1" || mal "la firma no es válida. No se ha instalado nada."
  local d e; d="$(codesign -dvv "$1" 2>&1)"; e="$(codesign -d --entitlements - --xml "$1" 2>/dev/null | plutil -convert json -o - -)"
  [ -n "${ADHOC:-}" ] || grep -qx "Authority=$FIRMA" <<< "$d" || mal "la firma no es de «$FIRMA»."
  grep -qx "Identifier=$ID" <<< "$d" || mal "el identificador no es $ID."
  grep -qE "flags=.*runtime" <<< "$d" || mal "falta el hardened runtime."
  # Solo micrófono y cámara, nada más.
  [ "$(tr -d '{} \n' <<< "$e" | tr ',' '\n' | sort | tr '\n' ' ')" = '"com.apple.security.device.audio-input":true "com.apple.security.device.camera":true ' ] || mal "los permisos de la firma no son los esperados: $e"
}
comprobar "$APP"
ditto "$APP" "$NUEVA"; comprobar "$NUEVA"

# Si la versión instalada está abierta, se le pide que se cierre, como con ⌘Q: guarda lo que tenga entre manos.
# Si tiene algo sin guardar o está grabando, pregunta ella, y aquí se espera un minuto. Nunca se fuerza.
abiertas() {
  osascript -l JavaScript - "$FINAL" "$1" <<'JS'
ObjC.import('AppKit')
function run(a) {
  const x = $.NSWorkspace.sharedWorkspace.runningApplications.js.filter(p => !p.bundleURL.isNil() && p.bundleURL.path.js === a[0])
  if (a[1] === 'cerrar') x.forEach(p => p.terminate)
  return x.length
}
JS
}
if [ "$(abiertas mirar)" != 0 ]; then
  echo "Cerrando la versión abierta…"; abiertas cerrar > /dev/null
  for _ in $(seq "${ESPERA:-60}"); do [ "$(abiertas mirar)" = 0 ] && break; sleep 1; done
  [ "$(abiertas mirar)" = 0 ] || mal "Instant sigue abierta: puede que tenga algo sin guardar. No se ha cambiado nada; ciérrala y vuelve a ejecutar este script."
fi

# Una versión anterior de Instant no se borra: se aparta con la fecha.
if [ -e "$FINAL" ]; then
  A="$(pwd)/anteriores"; mkdir -p "$A"; V="$A/Instant $(date '+%Y-%m-%d %H.%M.%S').app"
  mv -n "$FINAL" "$V"; [ ! -e "$FINAL" ] || mal "no he podido apartar la versión anterior."
  echo "Versión anterior apartada en: $V"
fi
mv -n "$NUEVA" "$FINAL"; [ ! -e "$NUEVA" ] || mal "no he podido dejar la app en $FINAL."
comprobar "$FINAL"
echo "Instalada: $FINAL"
[ -n "${NOABRIR:-}" ] || open "$FINAL"
