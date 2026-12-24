# Vídeo promocional de Vectopen

Cómo se hace (30 s, 16:9 y 9:16):

1. Ilustraciones en `~/.cache/vectopen_tests/promo_assets/undraw/` (por ahora
   `designer-girl.svg`, del espejo
   [balazser/undraw-svg-collection](https://github.com/balazser/undraw-svg-collection)).
2. Grabar con el Movie Maker de Godot (interfaz y cartel en inglés):

   ```bash
   E2E_TIMEOUT=900 E2E_ENV="PROMO_LANG=en" \
   E2E_ARGS="--write-movie $HOME/.cache/vectopen_tests/promo_en/f.png --fixed-fps 30" \
       test/run_e2e.sh promo_video_e2e
   grep '^MARK' ~/.cache/vectopen_tests/promo_video_e2e.log > ~/.cache/vectopen_tests/promo_en/marks.txt
   ```

3. Montar (tarjetas, rótulos, logo final, versión vertical):

   ```bash
   python3 tools/promo/make_promo.py ~/.cache/vectopen_tests/promo_en en
   ```

## Créditos y licencias

| Recurso | Autor | Licencia |
|---|---|---|
| Ilustración «designer girl» | Katerina Limpitsouni · [unDraw](https://undraw.co) | [Licencia unDraw](https://undraw.co/license): uso comercial, con cambios, sin atribución obligatoria. No se permite redistribuirlas en packs, entrenar IA ni enlazarlas directamente desde su web. |
| Tipografía Inter | Rasmus Andersson | SIL Open Font License 1.1 |
| Logo, interfaz y cartel | Vectopen | MIT |

No se usan logotipos de marcas ajenas. Otras ilustraciones válidas para más
piezas: [Open Peeps](https://www.openpeeps.com/) y
[Open Doodles](https://www.opendoodles.com/) (CC0, dominio público).

## Vídeo de la 0.2.5-beta (motion graphics)

Montaje nuevo, animado fotograma a fotograma (`make_promo_025.py`, Pillow +
NumPy → ffmpeg): fondo oscuro de marca con brillos, la app en una ventana
flotante con sombra y acercamiento a la zona de interés, capítulos numerados,
cifras animadas, comparativa, «se buscan desarrolladores» y cierre. Sin
música (se puede añadir con `--music pista.mp3`; usar solo pistas con licencia
libre y anotarlas aquí). Logo y tipografía Inter: los del propio proyecto.

```bash
# 1. grabar (interfaz en en / es)
E2E_TIMEOUT=1200 E2E_ENV="PROMO_LANG=en" \
E2E_ARGS="--write-movie $HOME/.cache/vectopen_tests/promo025_en/f.png --fixed-fps 30" \
    test/run_e2e.sh promo_025_e2e
grep '^MARK' ~/.cache/vectopen_tests/promo_025_e2e.log > ~/.cache/vectopen_tests/promo025_en/marks.txt
# 2. montar (16:9 y 9:16); --stills 3,10.5 saca fotogramas sueltos para revisar
python3 tools/promo/make_promo_025.py ~/.cache/vectopen_tests/promo025_en en ~/Vídeos/Vectopen_0.2.5
```

## Vídeo de la 0.3.2 (pieza de lanzamiento, 48 s, 1080p60)

Obra a pantalla completa grabada en 4K dentro de la app, cámara que sigue la
acción y cortes al pulso. Escenas: `bend vinyl tracks logo menu layout clones
stills app`. Música original sintetizada en `music_032.py` (sin muestras de
terceros). Tipografía Inter (OFL) y las de la app.

```bash
bash tools/promo/rec_032.sh 91 vinyl      # una vez por escena (hasta 4 a la vez)
python3 tools/promo/music_032.py ~/.cache/vectopen_promo032/music.wav
python3 tools/promo/make_promo_032.py en salida.mp4   # o es; --stills 1,5 para revisar
```
