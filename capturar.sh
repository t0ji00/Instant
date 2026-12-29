#!/bin/bash
# Dibuja la interfaz con el escritorio inventado, de cuatro en cuatro. No muestra ventanas ni lee la pantalla.
cd "$(dirname "$0")"
BIN="$(swift build -c release --show-bin-path)/Instant"
D=$(mktemp -d)
TODAS="seleccion:1-seleccion arrastre:2-arrastrar-con-lupa ventana:3-ventana color:4-color medir:5-medir editor:6-editor editor-claro:6-editor-claro editor-acercado:30-editor-acercado editor-fondo:7-editor-fondo editor-recortar:8-editor-recortar miniatura:9-miniatura historial:10-historial historial-buscar-claro:11-historial-buscar ajustes:12-ajustes texto:13-texto-y-qr larga:14-captura-larga permiso:15-permiso grabar:16-grabar grabando:17-grabando recortar:18-recortar historial-videos:19-historial-videos inicio:20-inicio inicio-claro:21-inicio-claro inicio-grabar:22-inicio-grabar inicio-tiempo:23-inicio-tiempo-propio inicio-permiso-claro:24-inicio-sin-permiso programar:25-programar-en-la-barra cuenta-atras:26-cuenta-atras ajustes-mitad:27-ajustes-a-mitad ajustes-mitad-claro:28-ajustes-a-mitad-claro historial-mitad:29-historial-a-mitad"
printf '%s\n' ${1:-$TODAS} | xargs -P 4 -I{} sh -c 'p="{}"; m="${p%%:*}"; "$0" --demo "$1/$m" --captura "$m" "capturas-demo/${p##*:}.png" 2>&1 | grep -v "^20.*Instant"' "$BIN" "$D"
rm -r "$D"
