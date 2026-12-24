#!/bin/sh
# Los archivos comunes se editan en app/ y se copian a central/
cd "$(dirname "$0")" && for f in app.css arrastre.js config.js nube.js local.js icono.svg; do cp "app/$f" "central/$f"; done
mkdir -p central/fuentes && cp app/fuentes/* central/fuentes/
