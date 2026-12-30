#!/usr/bin/env bash
# rec_033.sh <pantalla> <escena> [es|en] — graba una escena de test/e2e/promo_033_e2e.gd
# en 4K y en una pantalla invisible, en ~/.cache/vectopen_promo033/<escena>[_idioma]/
# STEP=15 guarda solo uno de cada 15 fotogramas (para revisar deprisa).
D=$1; P=$2; L=${3:-en}; W=$HOME/.cache/vectopen_par; N=$P; [ -n "$3" ] && N=${P}_$3
B=$HOME/.cache/vectopen_promo033; [ -n "$STEP" ] && B=$B/prueba
O=$B/$N; RT=$W/run$D; rm -rf "$O"; mkdir -p "$O" "$W/d/promo_$N" "$RT"; chmod 700 "$RT"
# carpeta de ejecución propia: si no, se desmonta el portal de documentos del usuario
env -u DISPLAY -u WAYLAND_DISPLAY XDG_RUNTIME_DIR=$RT setsid dbus-run-session -- kwin_wayland --virtual --width 3840 --height 2160 --no-lockscreen --no-global-shortcuts --socket wl-promo$D --exit-with-session "Xwayland :$D -ac -geometry 3840x2160" > $W/kwin_promo$D.log 2>&1 &
K=$!; trap 'kill -- -$K 2>/dev/null' EXIT
for i in $(seq 120); do [ -S /tmp/.X11-unix/X$D ] && break; sleep .25; done; sleep 1
cd ${CP:-$W/copy}
DISPLAY=:$D timeout -k 5 ${T:-1500} flatpak run --no-documents-portal --die-with-parent --nosocket=wayland --filesystem=$O --filesystem=$HOME/.cache/vectopen_promo033 --env=PART=$P --env=LANGV=$L --env=STEP=$STEP --env=OUT=$O --env=VX=$W/d/promo_$N --command=sh org.godotengine.Godot -c "XDG_DATA_HOME=\$VX exec /app/bin/godot-bin --path . --display-driver x11 --resolution 3840x2160 --fixed-fps 60 -s res://test/e2e/promo_033_e2e.gd" 2>&1 | sed 's/\x1b\[[0-9;]*m//g' > "$O/log.txt"
grep -aE '^(CUR|MARK)' "$O/log.txt" > "$O/marks.txt"
echo "$N fotogramas=$(ls $O | grep -c 'f0.*jpg') errores=$(grep -ac 'SCRIPT ERROR' $O/log.txt) $(grep -a ^RESULT $O/log.txt)"; grep -a -A3 'SCRIPT ERROR\|Parse Error' $O/log.txt | head -${NE:-10}
