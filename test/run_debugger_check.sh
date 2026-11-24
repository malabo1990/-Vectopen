#!/usr/bin/env bash
# Cuenta los avisos/errores que vería el DEPURADOR del editor de Godot
# (avisos de GDScript: solo se mandan por --remote-debug, no salen en el
# registro). Fase 1: cargar todos los scripts. Fase 2: arrancar la app 40 s.
# Uso: bash test/run_debugger_check.sh   → imprime la lista y «DEPURADOR: N»
cd "$(dirname "$0")/.."
OUT=$HOME/.cache/vectopen_tests/dbg; mkdir -p "$OUT"; rm -f "$OUT"/f1.jsonl "$OUT"/f2.jsonl
GD="flatpak run --command=godot org.godotengine.Godot --path ."
python3 test/tools/fake_debugger.py 6012 45 "$OUT/f1.jsonl" & sleep 1
timeout 70 $GD --remote-debug tcp://127.0.0.1:6012 --headless -s res://test/tools/load_all_scripts.gd > /dev/null 2>&1
wait
python3 test/tools/fake_debugger.py 6013 45 "$OUT/f2.jsonl" & sleep 1
$GD --remote-debug tcp://127.0.0.1:6013 --screen 1 > /dev/null 2>&1 & GP=$!
sleep 42; pkill -P $GP 2>/dev/null; kill $GP 2>/dev/null; wait 2>/dev/null
python3 - "$OUT" <<'PY'
import json, sys, os
seen = set()
for f in ("f1.jsonl", "f2.jsonl"):
    p = os.path.join(sys.argv[1], f)
    if not os.path.exists(p): continue
    for l in open(p):
        r = json.loads(l)
        seen.add("%s:%d %s | %s" % (r[4].replace("res://", ""), r[6], r[7], (r[8] or "")[:110]))
for s in sorted(seen): print(s)
print("DEPURADOR:", len(seen))
PY
