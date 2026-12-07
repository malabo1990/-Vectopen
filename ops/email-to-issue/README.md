# Informes por correo → issues de GitHub

Para usuarios **sin cuenta de GitHub**: en la app, *Contactar / informar de un
error ▸ Enviar por correo* abre su programa de correo con el informe dirigido
a `malabo1990+vectopen@gmail.com`. `Code.gs` (Google Apps Script en tu Gmail)
lo convierte en issue cada 10 minutos, sin publicar el correo del remitente,
y le contesta en privado con el enlace.

## Instalación (una vez, ~5 min)

1. **Token de GitHub** — github.com ▸ Settings ▸ Developer settings ▸
   *Fine-grained tokens* ▸ *Generate new token*:
   - Repository access: *Only select repositories* ▸ `malabo1990/-Vectopen`
   - Permissions ▸ Repository ▸ **Issues: Read and write** (nada más)
   - Caducidad: 1 año (apúntate renovarlo).
2. **Script** — script.google.com ▸ *Nuevo proyecto* ▸ pega `Code.gs`.
3. **Guardar el token** — ⚙ *Configuración del proyecto* ▸ *Propiedades del
   script* ▸ *Añadir*: nombre `GITHUB_TOKEN`, valor = el token.
4. **Activar** — elige la función `instalar` y pulsa *Ejecutar*; acepta los
   permisos (Gmail y conexión externa). Queda un disparador cada 10 minutos.
5. **Probar** — en la app, envía un informe por correo; en ≤10 min aparece el
   issue con las etiquetas `from-app` y `por-correo`, y el correo queda con la
   etiqueta `vectopen/issue-creado` en Gmail.

## Qué hace y qué no

- Solo acepta correos con la marca `<!-- vectopen-report … -->` de la app
  (el resto se etiqueta `vectopen/rechazado` y no se toca).
- Como mucho 3 informes por remitente y día (antispam).
- Quita del texto: el remitente, la línea **Contacto:**, cualquier dirección
  de correo y las rutas con nombre de usuario.
- Si GitHub falla (token caducado…), lo reintenta en la siguiente pasada; el
  error se ve en script.google.com ▸ *Ejecuciones*.
