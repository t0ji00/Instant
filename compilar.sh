#!/bin/bash
# Compila un producto y muestra solo los errores, sin colores.
cd "$(dirname "$0")"
swift build -c release --product "${1:-Instant}" 2>&1 | sed $'s/\033\\[[0-9;]*m//g' | grep -E "^/.*(error|warning): " | grep -vE "search path|Sendable|preconcurrency" | sort -u | cut -c1-330 | head -${2:-25}
