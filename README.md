# Vectopen — Free, Open-Source Vector Graphics Editor

**Vectopen** is a free, open-source vector graphics editor for **Windows, macOS and Linux**, built with **Godot Engine 4.7**. No account, no telemetry, no paid tier.

🌐 **Website:** https://malabo1990.github.io/vectopen-web/ · 📖 **Manual:** [English](https://malabo1990.github.io/vectopen-web/docs/) · [Español](https://malabo1990.github.io/vectopen-web/docs/es/) · 💬 **Telegram:** [t.me/vectopen](https://t.me/vectopen)

![Vectopen — Modern interface](https://malabo1990.github.io/vectopen-web/media/shots/modern_light.webp)

## Download

**Version 0.3.3** — [all files on the Releases page](https://github.com/malabo1990/-Vectopen/releases/tag/v0.3.3) · [what's new](https://malabo1990.github.io/vectopen-web/blog/post.html?p=2026-12-vectopen-0-3-3)

| System | Package |
|---|---|
| Windows 10/11 (x64) | `-setup.exe` installer, or `.zip` — extract and run `Vectopen.exe` |
| macOS (Intel + Apple Silicon) | universal `.dmg` / `.zip` — *not yet tested on a real Mac* |
| Linux (x86_64) | `.deb`, `.rpm`, portable `.tar.gz` |
| Android | `.apk` — preview |

The Windows and macOS builds are not signed yet: see the [installation guide](https://malabo1990.github.io/vectopen-web/docs/getting-started/installation/) for the Windows and macOS warnings.

## Features

- ✏️ **Drawing & node editing** — pen, Bézier and brush (with tablet pressure), full node editing; rectangles, ellipses, polygons, stars and a shape library (heart, drop, arrows, cloud…).
- 🖼️ **Vectorize images with AI** — turn logos, icons, scans and drawings into vector shapes ([VTracer](https://github.com/visioncortex/vtracer): Bézier, polygon or pixel output). Two **offline AI tools** prepare the image: **background removal** (U²-Net) and **×4 upscaling** (Real-ESRGAN). The models ship inside the app — nothing is uploaded. *(Linux and Windows, not yet confirmed on a real Windows PC; macOS on Apple Silicon only. Not on Android.)* [Guide →](https://malabo1990.github.io/vectopen-web/docs/objects/vectorize/)
- 🎨 **Colour & gradients** — solid, linear and radial gradients on fill **and stroke**, edited on the canvas.
- 🔁 **Repeat & patterns** — live copies in a grid, circle, mirror, along a path or scattered; 52 patterns and 29 procedural art generators, all vector.
- 🪣 **Smart Fill & path tools** — click any area closed by lines to fill it; trim, smooth, simplify and offset paths.
- 🧍 **3D person** — an adjustable human figure to pose, and any 3D view turned into vector outlines.
- ✨ **Effects, filters & shaders** — shadows, glow, bevel, 3D, overlays; image filters (frosted glass, grain, duotone, neon, glitch, halftone…); a live shader editor with templates.
- 🗂️ **Professional layers** — sub-layers, clipping masks, type icons, thumbnails, compact view, search filters.
- 📄 **Many artboards, huge files** — the `.vtc` format loads pages on demand: 1,000 pages / 100,000 objects open in ~1.4 s.
- 🔤 **Text & typography** — point and paragraph text, linked frames, drop caps, lists, tab stops with leaders, Google Fonts, per-letter effects, text to curves. **Text on any curve** (circle, ring, arc, Bézier path, brush stroke) stays editable with patterns, effects, masks and 3D blends.
- 📐 **Containers (auto layout)** — row, column, grid and wrap; gaps, margins and size are dragged on the canvas.
- 🖱️ **Quick-access card** — right-click in Smart shows only the tools for what is under the cursor.
- 🧩 **Scripts & add-ons** — a GDScript console with the Vectopen API; install add-ons from `.zip`, folder or `.gd`.
- 🤖 **MCP server** — let an AI agent drive a running Vectopen through the same undoable operations as the UI.
- 🖥️ **Three interfaces** — Smart, Modern and Pro; light/dark theme; 10 languages.
- 📤 **Export** — SVG, PDF, EPS, VTP, PNG, JPEG, WEBP, Godot scenes. **Import** — SVG (real Bézier curves), PNG/JPEG/WEBP, glTF.

## Run from source

Requires [Godot Engine 4.7+](https://godotengine.org/download/) (standard build, no .NET).

```bash
git clone https://github.com/malabo1990/-Vectopen.git
cd -Vectopen
godot --path . --editor
```

The main scene is `res://scenes/canvas/canvas.tscn`. The native parts (text shaping and the vectorizer) are Rust GDExtensions in `rust/`; packaged builds are produced with `tools/package_release.sh`.

## Project Structure

```
autoloads/          # Global singletons (GlobalEvents, DataRepository, ToolManager, etc.)
scenes/             # Godot scenes organized by subsystem
  canvas/           # Drawing canvas, artboard, bounding box, shape manager
  ui/               # Main editor UI, panels, dialogs, effects
scripts/            # Legacy script directory (canvas, UI, tools)
script_gdscript/    # Primary script directory
  core/             # Core math (DVec2 double-precision vector)
  data/             # Data resource manager and curve editor
  shapes/           # Vector shape implementations (Circle, Rectangle, Polygon, Path)
  system/           # Core systems (Performance, Theme, Import/Export, Effects)
  tools/            # All editing tools (MoveTool, PenTool, Beziertool, etc.)
  ui/               # UI component scripts
  utils/            # Utility scripts (cursor, ruler, tooltips, calculator)
tools/              # Tool wrapper scenes (select, move, pen, bezier, brush, etc.)
shader/             # GLSL shaders (SDF circle, smart cursor)
addons/             # Godot editor addons
  gdUnit4/          # Unit testing framework
  godot_mcp/        # MCP server for AI-assisted development
resources/          # Custom Godot Resource definitions
  data/             # VectopenProject, VectopenLayer, VectopenShape, VectopenArtboard
  themes/           # Dark and light theme resources
translations/       # i18n translation files (11 languages)
test/               # gdUnit4 test suites
icon/               # Application icons and UI icon library
docs/en/            # English documentation
  guides/           #   How-to guides (MCP, rendering, errors, save systems)
  reports/          #   Technical reports and reviews
  reference/        #   External references
docs/es/            # Spanish documentation
  guides/           #   Guías prácticas
  reports/          #   Informes técnicos
  reference/        #   Referencias externas
```

## Technology Stack

| Component | Technology |
|-----------|-----------|
| Engine | Godot 4.7 (GL Compatibility) |
| Language | GDScript (~98%) + Rust GDExtensions via [godot-rust](https://github.com/godot-rust/gdext) |
| Vectorizing | [VTracer](https://github.com/visioncortex/vtracer) |
| AI image tools | [ONNX Runtime](https://onnxruntime.ai/) (via `ort`): U²-Net-p (background removal), Real-ESRGAN General x4v3 (upscaling) |
| Testing | gdUnit4 (750+ unit tests) + interface tests that click the real UI |
| Format | `.vtc` (paged, compressed document container) — [specification](https://malabo1990.github.io/vectopen-web/docs/files/project-format/#technical-details) |

## Contributing

We welcome contributions! See [CONTRIBUTING.md](CONTRIBUTING.md) for details.

- 🐛 **Report bugs** — Open a [GitHub Issue](https://github.com/malabo1990/-Vectopen/issues)
- 💡 **Suggest features** — Start a discussion or open a feature request
- 🔧 **Submit PRs** — Fork the repo, create a branch, and open a Pull Request
- 🌐 **Translate** — Help with localization via the translation files in `translations/`

## Community

- **Telegram:** [t.me/vectopen](https://t.me/vectopen)
- **GitHub Issues:** [github.com/malabo1990/-Vectopen/issues](https://github.com/malabo1990/-Vectopen/issues)

## Author

**Vectopen** is created and maintained by **Casimiro Ondo Obiang** ([@malabo1990](https://github.com/malabo1990)). The project was started on **19 May 2025**, when this repository was created.

- 💬 Telegram: [t.me/vectopen](https://t.me/vectopen)
- 🐛 Issues: [github.com/malabo1990/-Vectopen/issues](https://github.com/malabo1990/-Vectopen/issues)
- ❤️ Support the project: [GitHub Sponsors](https://github.com/sponsors/malabo1990)

## License

**MIT License** — Copyright © 2025-2026 Casimiro Ondo Obiang (Malabo1990). See [LICENSE](LICENSE).

You may use, copy, modify, merge, publish, distribute, sublicense and sell copies of Vectopen, provided the copyright notice and the license text are kept in all copies or substantial portions of the software.

Vectopen includes third-party software (Godot Engine, godot-rust, VTracer, ONNX Runtime, the U²-Net and Real-ESRGAN models, a reduced version of Google's GNM Body model, the Inter font and Rust libraries), each under its own permissive license — see [THIRD_PARTY_NOTICES.txt](THIRD_PARTY_NOTICES.txt). Every release package includes both files.

## Acknowledgments

- Built with [Godot Engine](https://godotengine.org/)
- Testing via [gdUnit4](https://github.com/MikeSchulze/gdUnit4)
- Vectorizing by [VTracer](https://github.com/visioncortex/vtracer) (MIT); background removal with U²-Net ([rembg](https://github.com/danielgatis/rembg) model, Apache-2.0); upscaling with [Real-ESRGAN](https://github.com/xinntao/Real-ESRGAN) (BSD-3-Clause)
