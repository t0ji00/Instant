#!/bin/bash
# Compila y pasa las pruebas del núcleo, por grupos a la vez. No abre ventanas ni toca datos reales.
set -uo pipefail
cd "$(dirname "$0")"
swift build -c release --product Pruebas 2>&1 | grep -E "error:|warning:" | sort -u | head -20
BIN="$(swift build -c release --show-bin-path)/Pruebas"
D=$(mktemp -d); pids=(); G=(union "seleccion ordenes exportar" "editor historial" tapado lector video sincronia recorte escena cierre); mal=0
for i in "${!G[@]}"; do "$BIN" ${G[$i]} > "$D/$i" 2>&1 & pids+=($!); done
for i in "${!G[@]}"; do wait "${pids[$i]}" || mal=1; cat "$D/$i"; done
rm -r "$D"; exit $mal
