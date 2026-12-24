#!/usr/bin/env bash
# rec_032.sh <pantalla> <parte> — graba una escena de test/e2e/promo_032_e2e.gd en 4K,
# en una pantalla invisible. Fotogramas y puntero en ~/.cache/vectopen_promo032/<parte>/
D=$1; P=$2; W=$HOME/.cache/vectopen_par; O=$HOME/.cache/vectopen_promo032/$P
R=$(cd "$(dirname "$0")/../.." && pwd); rm -rf "$O"; mkdir -p "$O" "$W/d/promo_$P"
env -u DISPLAY -u WAYLAND_DISPLAY setsid dbus-run-session -- kwin_wayland --virtual --width 3840 --height 2160 --no-lockscreen --no-global-shortcuts --socket wl-promo$D --exit-with-session "Xwayland :$D -ac -geometry 3840x2160" > $W/kwin_promo$D.log 2>&1 &
K=$!; trap 'kill -- -$K 2>/dev/null' EXIT
for i in $(seq 80); do [ -S /tmp/.X11-unix/X$D ] && break; sleep .25; done; sleep 1
cd $W/copy
DISPLAY=:$D timeout -k 5 ${T:-240} flatpak run --no-documents-portal --die-with-parent --nosocket=wayland --filesystem=$O --env=PART=$P --env=OUT=$O --env=VX=$W/d/promo_$P --command=sh org.godotengine.Godot -c "XDG_DATA_HOME=\$VX exec /app/bin/godot-bin --path . --display-driver x11 --resolution 3840x2160 --fixed-fps 60 -s res://test/e2e/promo_032_e2e.gd" 2>&1 | sed 's/\x1b\[[0-9;]*m//g' > "$O/log.txt"
grep -aE '^(CUR|MARK)' "$O/log.txt" > "$O/marks.txt"
echo "$P fotogramas=$(ls $O | grep -c jpg) errores=$(grep -ac 'SCRIPT ERROR' $O/log.txt) $(grep -a ^RESULT $O/log.txt)"; grep -a -A2 'SCRIPT ERROR' $O/log.txt | head -8
