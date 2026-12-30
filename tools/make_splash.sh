#!/usr/bin/env bash
# =============================================================================
# Genera la pantalla de arranque (icon/logo/Splash.png, 1920 × 1080): logo
# original (logo_vectopen_splash.png = logo_vectopen.svg en alta) y la
# versión de project.godot: así el splash nunca se queda en una versión vieja.
# Lo ejecuta el GitHub Action «Release» antes de exportar; a mano:
#   tools/make_splash.sh            (necesita ImageMagick 7: `magick`)
#   tools/make_splash.sh --check    (falla si la imagen es de otra versión)
# La versión queda también como comentario del PNG: es lo que mira --check, y
# package_release.sh no empaqueta si no coincide (la 0.3.3 salió con «v0.3.2»).
# =============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="$(sed -n 's/^config\/version="\(.*\)"/\1/p' project.godot)"
YEAR="$(date +%Y)"
BG="#f4f5fb"          # = boot_splash/bg_color en project.godot
F=assets/fonts
OUT=icon/logo/Splash.png
IM="$(command -v magick || echo convert)"
if [ "${1:-}" = "--check" ]; then
	HAS="$("$IM" "$OUT" -format '%c' info: 2>/dev/null)"
	[ "$HAS" = "Vectopen $VERSION" ] && exit 0
	echo "ERROR: $OUT no es de la $VERSION (dice «${HAS:-sin versión}»)." >&2
	echo "Ejecuta tools/make_splash.sh y vuelve a exportar ANTES de empaquetar." >&2
	exit 1
fi
PW=$(( 40 + 12 * ${#VERSION} ))   # ancho de la etiqueta según la versión
"$IM" -size 1920x1080 "xc:$BG" \
  icon/logo/logo_vectopen_splash.png -gravity center -geometry +0-110 -composite \
  -font "$F/Inter-Regular.ttf" -pointsize 25 -fill "#6a6e80" -annotate +0+108 "Free and open-source vector editor" \
  \( -size ${PW}x40 xc:none -fill "#1b1a21" -draw "roundrectangle 0,0 $((PW - 1)),39 20,20" \
     -font "$F/Inter-SemiBold.ttf" -pointsize 20 -fill white -gravity center -annotate +0+0 "v$VERSION" \) \
  -gravity center -geometry +0+176 -composite \
  -gravity south -font "$F/Inter-Regular.ttf" -pointsize 17 -fill "#9a9db0" \
  -annotate +0+46 "© 2025–$YEAR Casimiro Ondo Obiang · MIT License · github.com/malabo1990/-Vectopen" \
  -strip "$OUT"
# aparte: -strip también quitaría el comentario al guardar
"$IM" "$OUT" -set comment "Vectopen $VERSION" -define png:exclude-chunk=date,tIME "$OUT"
echo "Splash v$VERSION → $OUT"
