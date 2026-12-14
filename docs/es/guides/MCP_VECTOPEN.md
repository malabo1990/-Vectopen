# MCP de Vectopen (0.2.0)

Servidor MCP dentro de la app: `http://127.0.0.1:6520/mcp`, con token
(Preferencias › Integraciones IA). Solo escucha en el propio equipo.

## Principio: tocar solo lo pedido, gastar pocos tokens

- **Ids cortos**: `@Página/Objeto` (o `@Objeto` si el nombre es único en la
  página activa). Las rutas absolutas `/root/…` siguen valiendo.
- Cada herramienta actúa **solo** sobre los `ids` que le pasas (si no, sobre
  la selección) y devuelve **solo** lo cambiado o pedido.
- Leer o cambiar propiedades **no** cambia la selección del usuario.
- Cada cambio es **un paso** de deshacer.

## Herramientas

| Herramienta | Para qué |
|---|---|
| `find` | Buscar por nombre, texto o tipo → solo ids |
| `tree` | Árbol compacto de una página (`depth`, `parent`, `detail`) |
| `get` | Leer solo las propiedades pedidas (`props`) |
| `set` | Cambiar varias propiedades en un paso; convierte `#hex`, `[x,y]` |
| `action` | Acciones del menú: agrupar, booleanas, texto en trazado, 3D, alinear… |
| `api` | Toda la API de scripts: `api(method, args)`; sin método, la referencia |
| `settings` | Modo de interfaz, tema, idioma, rejilla, imán, cursor, autoguardado… |
| `addons` | Complementos: list, enable, disable, reload |
| `script` | Scripts de la pestaña Script: list, run (necesita «Permitir scripts») |

Siguen las de 0.1: `get_project_info`, `list_artboards`, `get_canvas_tree`,
`get_selection`, `set_selection`, `clear_selection`, `get_properties`,
`set_property`, `create_shape`, `create_text`, `delete_selected`, `undo`,
`redo`, `export_artboard`.

## Ejemplos

```json
{"name": "find", "arguments": {"query": "logo"}}
{"name": "set", "arguments": {"ids": ["@Portada/Logo"], "values": {"fill_color": "#1a73e8", "width": 240}}}
{"name": "action", "arguments": {"id": "boolean_union", "ids": ["@Portada/A", "@Portada/B"]}}
{"name": "api", "arguments": {"method": "add_star", "args": [[400, 300], 80, 6]}}
{"name": "settings", "arguments": {"values": {"grid": true, "grid_size": 8}}}
```

## Scripts

Un script es código libre, así que ejecutarlo por MCP va **apagado** por
defecto: actívalo en Preferencias › Integraciones IA › «Permitir scripts».
Ninguna herramienta MCP puede activarlo. Todo el script es un paso de
deshacer; si falla, no cambia nada.

Prueba: `test/e2e/mcp_tools_ext_e2e.gd`.
