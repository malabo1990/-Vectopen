extends Node

## Vectopen Pro ThemeManager
## Genera el Theme de runtime desde los tokens de diseño (docs/design/design-tokens.json).
## Modos: dark (Vectopen Oscuro) / light (Vectopen Claro). Preferencia y overrides
## de color del usuario en user://vectopen_theme.cfg. Por defecto: CLARO.

signal theme_changed(mode: String)
signal color_slot_changed(slot_name: String, color: Color)

const CONFIG_PATH := "user://vectopen_theme.cfg"

enum Slot {
	PANEL_BG,
	PANEL_SURFACE,
	PANEL_TEXT,
	ACCENT,
	AFFIRMATIVE,
	NEGATIVE,
	BUTTON_BG,
	BUTTON_HOVER,
	BUTTON_PRESSED,
	BUTTON_TEXT,
	TOOLBAR_BG,
	RULER_BG,
	CANVAS_BG,
	ARBOARD_BG,
	INPUT_BG,
	INPUT_BORDER,
	SCROLLBAR_BG,
	SCROLLBAR_GRAB,
	WIDGET_BG,
	BORDER,
	TEXT_SECONDARY,
	TEXT_DISABLED,
	SURFACE_RAISED,  # chip/fila resaltada (barra de herramientas, selección suave)
	ACCENT_SOFT,     # tinte de acento a baja opacidad (relleno de selección)
	# Tokens semánticos avanzados de diseño:
	INPUT_HOVER,
	INPUT_FOCUS,
	BORDER_STRONG,
	TEXT_MUTED,
	ICON_PRIMARY,
	ICON_MUTED,
	ACCENT_HOVER,
	BUTTON_SELECTED,
	WARNING,
}

const SLOT_NAMES: Dictionary = {
	Slot.PANEL_BG: "panel_bg",
	Slot.PANEL_SURFACE: "panel_surface",
	Slot.PANEL_TEXT: "panel_text",
	Slot.ACCENT: "accent",
	Slot.AFFIRMATIVE: "affirmative",
	Slot.NEGATIVE: "negative",
	Slot.BUTTON_BG: "button_bg",
	Slot.BUTTON_HOVER: "button_hover",
	Slot.BUTTON_PRESSED: "button_pressed",
	Slot.BUTTON_TEXT: "button_text",
	Slot.TOOLBAR_BG: "toolbar_bg",
	Slot.RULER_BG: "ruler_bg",
	Slot.CANVAS_BG: "canvas_bg",
	Slot.ARBOARD_BG: "artboard_bg",
	Slot.INPUT_BG: "input_bg",
	Slot.INPUT_BORDER: "input_border",
	Slot.SCROLLBAR_BG: "scrollbar_bg",
	Slot.SCROLLBAR_GRAB: "scrollbar_grab",
	Slot.WIDGET_BG: "widget_bg",
	Slot.BORDER: "border",
	Slot.TEXT_SECONDARY: "text_secondary",
	Slot.TEXT_DISABLED: "text_disabled",
	Slot.SURFACE_RAISED: "surface_raised",
	Slot.ACCENT_SOFT: "accent_soft",
	Slot.INPUT_HOVER: "input_hover",
	Slot.INPUT_FOCUS: "input_focus",
	Slot.BORDER_STRONG: "border_strong",
	Slot.TEXT_MUTED: "text_muted",
	Slot.ICON_PRIMARY: "icon_primary",
	Slot.ICON_MUTED: "icon_muted",
	Slot.ACCENT_HOVER: "accent_hover",
	Slot.BUTTON_SELECTED: "button_selected",
	Slot.WARNING: "warning",
}

# ============================================================================
#                             TOKENS — MODO OSCURO (DARK)
# ============================================================================

const DARK_PALETTE: Dictionary = {
	Slot.PANEL_BG: Color(0.125, 0.125, 0.125, 1.0), # #202020
	Slot.PANEL_SURFACE: Color(0.145, 0.145, 0.145, 1.0), # #252525
	Slot.PANEL_TEXT: Color(0.941, 0.941, 0.941, 1.0), # #F0F0F0
	Slot.ACCENT: Color(0.35, 0.50, 0.68, 1.0), # #5980AD — tono de acento suave y neutro
	Slot.ACCENT_HOVER: Color(0.42, 0.58, 0.78, 1.0), # #6B94C7
	Slot.AFFIRMATIVE: Color(0.188, 0.82, 0.345, 1.0),
	Slot.NEGATIVE: Color(1.0, 0.271, 0.227, 1.0),
	Slot.WARNING: Color(0.941, 0.647, 0.0, 1.0),
	Slot.BUTTON_BG: Color(0.141, 0.141, 0.141, 1.0), # #242424 (casi mismo tono de panel)
	Slot.BUTTON_HOVER: Color(0.180, 0.180, 0.180, 1.0), # #2E2E2E
	Slot.BUTTON_PRESSED: Color(0.220, 0.220, 0.220, 1.0), # #383838
	Slot.BUTTON_TEXT: Color(0.941, 0.941, 0.941, 1.0),
	Slot.BUTTON_SELECTED: Color(0.25, 0.35, 0.48, 1.0), # #40597A — selección sobria, no chillona
	Slot.TOOLBAR_BG: Color(0.094, 0.094, 0.094, 1.0), # #181818
	Slot.RULER_BG: Color(0.078, 0.078, 0.078, 1.0), # #141414
	Slot.CANVAS_BG: Color(0.094, 0.094, 0.094, 1.0), # #181818
	Slot.ARBOARD_BG: Color(1, 1, 1, 1),
	Slot.INPUT_BG: Color(0.094, 0.094, 0.094, 1.0), # #181818
	Slot.INPUT_HOVER: Color(0.176, 0.176, 0.176, 1.0), # #2D2D2D
	Slot.INPUT_FOCUS: Color(0.078, 0.078, 0.078, 1.0), # #141414
	Slot.INPUT_BORDER: Color(0.220, 0.220, 0.220, 1.0), # #383838
	Slot.SCROLLBAR_BG: Color(0, 0, 0, 0.15),
	Slot.SCROLLBAR_GRAB: Color(0.32, 0.32, 0.35, 1.0),
	Slot.WIDGET_BG: Color(0.125, 0.125, 0.125, 1.0),
	Slot.BORDER: Color(0.220, 0.220, 0.220, 1.0), # #383838
	Slot.BORDER_STRONG: Color(0.282, 0.282, 0.282, 1.0), # #484848
	Slot.TEXT_SECONDARY: Color(0.663, 0.663, 0.663, 1.0), # #A9A9A9
	Slot.TEXT_MUTED: Color(0.451, 0.451, 0.451, 1.0), # #737373
	Slot.TEXT_DISABLED: Color(0.314, 0.314, 0.314, 1.0),
	Slot.ICON_PRIMARY: Color(0.831, 0.831, 0.831, 1.0), # #D4D4D4
	Slot.ICON_MUTED: Color(0.451, 0.451, 0.451, 1.0), # #737373
	Slot.SURFACE_RAISED: Color(0.176, 0.176, 0.176, 1.0), # #2D2D2D
	Slot.ACCENT_SOFT: Color(0.35, 0.50, 0.68, 0.20),
}

# ============================================================================
#                             TOKENS — MODO CLARO (WHITE / BLANCO)
# ============================================================================

const LIGHT_PALETTE: Dictionary = {
	Slot.PANEL_BG: Color(1.0, 1.0, 1.0, 1.0), # #FFFFFF
	Slot.PANEL_SURFACE: Color(0.969, 0.969, 0.969, 1.0), # #F7F7F7
	Slot.PANEL_TEXT: Color(0.11, 0.11, 0.118, 1.0), # #1C1C1E / #202020
	Slot.ACCENT: Color(0.22, 0.44, 0.68, 1.0), # #3870AD — azul pizarra neutro y suave
	Slot.ACCENT_HOVER: Color(0.18, 0.38, 0.60, 1.0), # #2E6199
	Slot.AFFIRMATIVE: Color(0.204, 0.78, 0.349, 1.0),
	Slot.NEGATIVE: Color(1.0, 0.231, 0.188, 1.0),
	Slot.WARNING: Color(0.961, 0.651, 0.137, 1.0), # #F5A623
	Slot.BUTTON_BG: Color(0.969, 0.969, 0.969, 1.0), # #F7F7F7 (integrado con el panel)
	Slot.BUTTON_HOVER: Color(0.918, 0.918, 0.918, 1.0), # #EAEAEA (+ contraste)
	Slot.BUTTON_PRESSED: Color(0.875, 0.875, 0.875, 1.0), # #DFDFDF (+ contraste)
	Slot.BUTTON_TEXT: Color(0.125, 0.125, 0.125, 1.0),
	Slot.BUTTON_SELECTED: Color(0.82, 0.88, 0.94, 1.0), # #D1E0F0 — fondo seleccionado sutil con contraste
	Slot.TOOLBAR_BG: Color(0.969, 0.969, 0.969, 1.0), # #F7F7F7
	Slot.RULER_BG: Color(0.933, 0.933, 0.933, 1.0), # #EEEEEE
	Slot.CANVAS_BG: Color(0.953, 0.953, 0.953, 1.0), # #F3F3F3
	Slot.ARBOARD_BG: Color(1, 1, 1, 1),
	Slot.INPUT_BG: Color(0.925, 0.925, 0.925, 1.0), # #ECECEC
	Slot.INPUT_HOVER: Color(0.894, 0.894, 0.894, 1.0), # #E4E4E4
	Slot.INPUT_FOCUS: Color(1.0, 1.0, 1.0, 1.0), # #FFFFFF
	Slot.INPUT_BORDER: Color(0.835, 0.835, 0.835, 1.0), # #D5D5D5
	Slot.SCROLLBAR_BG: Color(0, 0, 0, 0.05),
	Slot.SCROLLBAR_GRAB: Color(0, 0, 0, 0.25),
	Slot.WIDGET_BG: Color(1, 1, 1, 1),
	Slot.BORDER: Color(0.835, 0.835, 0.835, 1.0), # #D5D5D5
	Slot.BORDER_STRONG: Color(0.745, 0.745, 0.745, 1.0), # #BEBEBE
	Slot.TEXT_SECONDARY: Color(0.40, 0.40, 0.40, 1.0), # #666666
	Slot.TEXT_MUTED: Color(0.533, 0.533, 0.533, 1.0), # #888888
	Slot.TEXT_DISABLED: Color(0.667, 0.667, 0.667, 1.0),
	Slot.ICON_PRIMARY: Color(0.20, 0.20, 0.20, 1.0), # #333333
	Slot.ICON_MUTED: Color(0.467, 0.467, 0.467, 1.0), # #777777
	Slot.SURFACE_RAISED: Color(0.941, 0.941, 0.941, 1.0), # #F0F0F0
	Slot.ACCENT_SOFT: Color(0.22, 0.44, 0.68, 0.12),
}

# ============================================================================
#                       TOKENS — MODO AZUL GODOT ENGINE
# ============================================================================

const GODOT_BLUE_PALETTE: Dictionary = {
	Slot.PANEL_BG: Color(0.188, 0.212, 0.255, 1.0), # #303641
	Slot.PANEL_SURFACE: Color(0.212, 0.239, 0.282, 1.0), # #363D48
	Slot.PANEL_TEXT: Color(0.906, 0.918, 0.941, 1.0), # #E7EAF0
	Slot.ACCENT: Color(0.439, 0.729, 0.980, 1.0), # #70BAFA
	Slot.ACCENT_HOVER: Color(0.510, 0.773, 1.0, 1.0), # #82C5FF
	Slot.AFFIRMATIVE: Color(0.188, 0.82, 0.345, 1.0),
	Slot.NEGATIVE: Color(1.0, 0.271, 0.227, 1.0),
	Slot.WARNING: Color(0.910, 0.722, 0.224, 1.0), # #E8B839
	Slot.BUTTON_BG: Color(0.173, 0.196, 0.239, 1.0), # #2C323D (casi mismo tono de panel)
	Slot.BUTTON_HOVER: Color(0.227, 0.259, 0.314, 1.0), # #3A4250
	Slot.BUTTON_PRESSED: Color(0.267, 0.306, 0.369, 1.0), # #444E5E
	Slot.BUTTON_TEXT: Color(0.906, 0.918, 0.941, 1.0),
	Slot.BUTTON_SELECTED: Color(0.439, 0.729, 0.980, 1.0),
	Slot.TOOLBAR_BG: Color(0.145, 0.165, 0.200, 1.0), # #252A33
	Slot.RULER_BG: Color(0.125, 0.141, 0.173, 1.0), # #20242C
	Slot.CANVAS_BG: Color(0.145, 0.165, 0.200, 1.0), # #252A33
	Slot.ARBOARD_BG: Color(1, 1, 1, 1),
	Slot.INPUT_BG: Color(0.145, 0.165, 0.196, 1.0), # #252A32
	Slot.INPUT_HOVER: Color(0.243, 0.275, 0.325, 1.0), # #3E4653
	Slot.INPUT_FOCUS: Color(0.122, 0.137, 0.169, 1.0), # #1F232B
	Slot.INPUT_BORDER: Color(0.290, 0.325, 0.380, 1.0), # #4A5361
	Slot.SCROLLBAR_BG: Color(0, 0, 0, 0.15),
	Slot.SCROLLBAR_GRAB: Color(0.35, 0.40, 0.50, 1.0),
	Slot.WIDGET_BG: Color(0.188, 0.212, 0.255, 1.0),
	Slot.BORDER: Color(0.290, 0.325, 0.380, 1.0), # #4A5361
	Slot.BORDER_STRONG: Color(0.365, 0.408, 0.478, 1.0), # #5D687A
	Slot.TEXT_SECONDARY: Color(0.718, 0.745, 0.788, 1.0), # #B7BEC9
	Slot.TEXT_MUTED: Color(0.522, 0.557, 0.608, 1.0), # #858E9B
	Slot.TEXT_DISABLED: Color(0.361, 0.388, 0.439, 1.0),
	Slot.ICON_PRIMARY: Color(0.812, 0.835, 0.878, 1.0), # #CFD5E0
	Slot.ICON_MUTED: Color(0.522, 0.557, 0.608, 1.0), # #858E9B
	Slot.SURFACE_RAISED: Color(0.243, 0.275, 0.325, 1.0), # #3E4653
	Slot.ACCENT_SOFT: Color(0.439, 0.729, 0.980, 0.22),
}

# ============================================================================
#                       TOKENS — MODO GRIS DE BLENDER
# ============================================================================

const BLENDER_GRAY_PALETTE: Dictionary = {
	Slot.PANEL_BG: Color(0.220, 0.220, 0.220, 1.0), # #383838
	Slot.PANEL_SURFACE: Color(0.251, 0.251, 0.251, 1.0), # #404040
	Slot.PANEL_TEXT: Color(0.898, 0.898, 0.898, 1.0), # #E5E5E5
	Slot.ACCENT: Color(0.278, 0.447, 0.702, 1.0), # #4772B3 Blender Blue (active widget/highlight)
	Slot.ACCENT_HOVER: Color(0.337, 0.502, 0.761, 1.0), # #5680C2
	Slot.AFFIRMATIVE: Color(0.25, 0.75, 0.35, 1.0),
	Slot.NEGATIVE: Color(0.90, 0.25, 0.25, 1.0),
	Slot.WARNING: Color(0.898, 0.690, 0.165, 1.0),
	Slot.BUTTON_BG: Color(0.204, 0.204, 0.204, 1.0), # #343434 (casi mismo tono de panel)
	Slot.BUTTON_HOVER: Color(0.239, 0.239, 0.239, 1.0), # #3D3D3D
	Slot.BUTTON_PRESSED: Color(0.275, 0.275, 0.275, 1.0), # #464646
	Slot.BUTTON_TEXT: Color(0.898, 0.898, 0.898, 1.0),
	Slot.BUTTON_SELECTED: Color(0.278, 0.447, 0.702, 1.0),
	Slot.TOOLBAR_BG: Color(0.188, 0.188, 0.188, 1.0), # #303030
	Slot.RULER_BG: Color(0.150, 0.150, 0.150, 1.0),
	Slot.CANVAS_BG: Color(0.188, 0.188, 0.188, 1.0), # #303030
	Slot.ARBOARD_BG: Color(1, 1, 1, 1),
	Slot.INPUT_BG: Color(0.169, 0.169, 0.169, 1.0), # #2B2B2B
	Slot.INPUT_HOVER: Color(0.271, 0.271, 0.271, 1.0), # #454545
	Slot.INPUT_FOCUS: Color(0.133, 0.133, 0.133, 1.0), # #222222
	Slot.INPUT_BORDER: Color(0.200, 0.200, 0.200, 1.0), # #333333 sutil como en Blender
	Slot.SCROLLBAR_BG: Color(0, 0, 0, 0.15),
	Slot.SCROLLBAR_GRAB: Color(0.40, 0.40, 0.40, 1.0),
	Slot.WIDGET_BG: Color(0.220, 0.220, 0.220, 1.0),
	Slot.BORDER: Color(0.200, 0.200, 0.200, 1.0), # #333333 sin marco naranja chillón
	Slot.BORDER_STRONG: Color(0.267, 0.267, 0.267, 1.0), # #444444
	Slot.TEXT_SECONDARY: Color(0.690, 0.690, 0.690, 1.0), # #B0B0B0
	Slot.TEXT_MUTED: Color(0.522, 0.522, 0.522, 1.0), # #858585
	Slot.TEXT_DISABLED: Color(0.376, 0.376, 0.376, 1.0),
	Slot.ICON_PRIMARY: Color(0.800, 0.800, 0.800, 1.0), # #CCCCCC
	Slot.ICON_MUTED: Color(0.522, 0.522, 0.522, 1.0), # #858585
	Slot.SURFACE_RAISED: Color(0.271, 0.271, 0.271, 1.0), # #454545
	Slot.ACCENT_SOFT: Color(0.278, 0.447, 0.702, 0.22),
}

# ============================================================================
#                      TOKENS — MODO DARK CONTRASTE
# ============================================================================

const DARK_CONTRAST_PALETTE: Dictionary = {
	Slot.PANEL_BG: Color(0.094, 0.094, 0.094, 1.0), # #181818
	Slot.PANEL_SURFACE: Color(0.125, 0.125, 0.125, 1.0), # #202020
	Slot.PANEL_TEXT: Color(1.0, 1.0, 1.0, 1.0), # #FFFFFF
	Slot.ACCENT: Color(0.40, 0.70, 0.92, 1.0), # #66B2EB — contraste legible y nítido pero no estridente
	Slot.ACCENT_HOVER: Color(0.50, 0.78, 0.98, 1.0),
	Slot.AFFIRMATIVE: Color(0.0, 1.0, 0.4, 1.0),
	Slot.NEGATIVE: Color(1.0, 0.2, 0.2, 1.0),
	Slot.WARNING: Color(1.0, 0.80, 0.0, 1.0),
	Slot.BUTTON_BG: Color(0.133, 0.133, 0.133, 1.0), # #222222
	Slot.BUTTON_HOVER: Color(0.188, 0.188, 0.188, 1.0), # #303030
	Slot.BUTTON_PRESSED: Color(0.251, 0.251, 0.251, 1.0), # #404040
	Slot.BUTTON_TEXT: Color(1.0, 1.0, 1.0, 1.0),
	Slot.BUTTON_SELECTED: Color(0.22, 0.38, 0.54, 1.0),
	Slot.TOOLBAR_BG: Color(0.063, 0.063, 0.063, 1.0), # #101010
	Slot.RULER_BG: Color(0.051, 0.051, 0.051, 1.0), # #0D0D0D
	Slot.CANVAS_BG: Color(0.063, 0.063, 0.063, 1.0), # #101010
	Slot.ARBOARD_BG: Color(1, 1, 1, 1),
	Slot.INPUT_BG: Color(0.157, 0.157, 0.157, 1.0), # #282828
	Slot.INPUT_HOVER: Color(0.200, 0.200, 0.200, 1.0), # #333333
	Slot.INPUT_FOCUS: Color(0.122, 0.122, 0.122, 1.0), # #1F1F1F
	Slot.INPUT_BORDER: Color(0.353, 0.353, 0.353, 1.0), # #5A5A5A
	Slot.SCROLLBAR_BG: Color(0, 0, 0, 0.30),
	Slot.SCROLLBAR_GRAB: Color(0.55, 0.55, 0.60, 1.0),
	Slot.WIDGET_BG: Color(0.094, 0.094, 0.094, 1.0),
	Slot.BORDER: Color(0.267, 0.267, 0.267, 1.0), # #444444
	Slot.BORDER_STRONG: Color(0.353, 0.353, 0.353, 1.0), # #5A5A5A
	Slot.TEXT_SECONDARY: Color(0.784, 0.784, 0.784, 1.0), # #C8C8C8
	Slot.TEXT_MUTED: Color(0.600, 0.600, 0.600, 1.0), # #999999
	Slot.TEXT_DISABLED: Color(0.400, 0.400, 0.400, 1.0),
	Slot.ICON_PRIMARY: Color(1.0, 1.0, 1.0, 1.0), # #FFFFFF
	Slot.ICON_MUTED: Color(0.600, 0.600, 0.600, 1.0), # #999999
	Slot.SURFACE_RAISED: Color(0.157, 0.157, 0.157, 1.0), # #282828
	Slot.ACCENT_SOFT: Color(0.40, 0.70, 0.92, 0.22),
}

# ============================================================================
#      TOKENS — ACCESIBILIDAD: DALTONISMO CLARO (OKABE-ITO)
# ============================================================================
# Paleta validada científicamente para protanopía, deuteranopía y tritanopía:
# acento azul (#0072B2), negativo bermellón (#D55E00), aviso ámbar (#E69F00),
# afirmativo verde-azulado (#009E73) y bordes nítidos de alto contraste.

const COLORBLIND_LIGHT_PALETTE: Dictionary = {
	Slot.PANEL_BG: Color(1.0, 1.0, 1.0, 1.0), # #FFFFFF
	Slot.PANEL_SURFACE: Color(0.961, 0.965, 0.973, 1.0), # #F5F6F8
	Slot.PANEL_TEXT: Color(0.067, 0.075, 0.094, 1.0), # #111318
	Slot.ACCENT: Color(0.0, 0.447, 0.698, 1.0), # #0072B2 Okabe-Ito Blue
	Slot.ACCENT_HOVER: Color(0.0, 0.353, 0.553, 1.0), # #005A8D
	Slot.AFFIRMATIVE: Color(0.0, 0.620, 0.451, 1.0), # #009E73 Okabe-Ito Bluish Green
	Slot.NEGATIVE: Color(0.835, 0.369, 0.0, 1.0), # #D55E00 Okabe-Ito Vermilion
	Slot.WARNING: Color(0.902, 0.624, 0.0, 1.0), # #E69F00 Okabe-Ito Orange
	Slot.BUTTON_BG: Color(0.953, 0.961, 0.973, 1.0), # #F3F5F8
	Slot.BUTTON_HOVER: Color(0.878, 0.906, 0.941, 1.0), # #E0E7F0
	Slot.BUTTON_PRESSED: Color(0.800, 0.855, 0.918, 1.0), # #CCDAEA
	Slot.BUTTON_TEXT: Color(0.067, 0.075, 0.094, 1.0),
	Slot.BUTTON_SELECTED: Color(0.761, 0.871, 0.949, 1.0), # #C2DEF2
	Slot.TOOLBAR_BG: Color(0.949, 0.957, 0.969, 1.0),
	Slot.RULER_BG: Color(0.910, 0.922, 0.941, 1.0),
	Slot.CANVAS_BG: Color(0.929, 0.937, 0.953, 1.0),
	Slot.ARBOARD_BG: Color(1, 1, 1, 1),
	Slot.INPUT_BG: Color(0.929, 0.937, 0.953, 1.0),
	Slot.INPUT_HOVER: Color(0.875, 0.894, 0.922, 1.0),
	Slot.INPUT_FOCUS: Color(1.0, 1.0, 1.0, 1.0),
	Slot.INPUT_BORDER: Color(0.561, 0.588, 0.639, 1.0), # #8F96A3
	Slot.SCROLLBAR_BG: Color(0, 0, 0, 0.08),
	Slot.SCROLLBAR_GRAB: Color(0.35, 0.40, 0.48, 0.60),
	Slot.WIDGET_BG: Color(1, 1, 1, 1),
	Slot.BORDER: Color(0.561, 0.588, 0.639, 1.0), # #8F96A3
	Slot.BORDER_STRONG: Color(0.392, 0.424, 0.475, 1.0), # #646C79
	Slot.TEXT_SECONDARY: Color(0.247, 0.271, 0.314, 1.0), # #3F4550
	Slot.TEXT_MUTED: Color(0.376, 0.404, 0.455, 1.0),
	Slot.TEXT_DISABLED: Color(0.541, 0.569, 0.616, 1.0),
	Slot.ICON_PRIMARY: Color(0.067, 0.075, 0.094, 1.0),
	Slot.ICON_MUTED: Color(0.314, 0.341, 0.392, 1.0),
	Slot.SURFACE_RAISED: Color(0.898, 0.918, 0.949, 1.0),
	Slot.ACCENT_SOFT: Color(0.0, 0.447, 0.698, 0.16),
}

# ============================================================================
#      TOKENS — ACCESIBILIDAD: DALTONISMO OSCURO (OKABE-ITO)
# ============================================================================

const COLORBLIND_DARK_PALETTE: Dictionary = {
	Slot.PANEL_BG: Color(0.078, 0.086, 0.102, 1.0), # #14161A
	Slot.PANEL_SURFACE: Color(0.114, 0.125, 0.149, 1.0), # #1D2026
	Slot.PANEL_TEXT: Color(0.961, 0.969, 0.980, 1.0), # #F5F7FA
	Slot.ACCENT: Color(0.337, 0.706, 0.914, 1.0), # #56B4E9 Okabe-Ito Sky Blue
	Slot.ACCENT_HOVER: Color(0.486, 0.784, 0.949, 1.0), # #7CC8F2
	Slot.AFFIRMATIVE: Color(0.0, 0.722, 0.580, 1.0), # #00B894 Teal
	Slot.NEGATIVE: Color(0.941, 0.471, 0.188, 1.0), # #F07830 Bright Vermilion
	Slot.WARNING: Color(0.941, 0.769, 0.098, 1.0), # #F0C419 Okabe-Ito Yellow
	Slot.BUTTON_BG: Color(0.129, 0.141, 0.169, 1.0),
	Slot.BUTTON_HOVER: Color(0.188, 0.212, 0.255, 1.0),
	Slot.BUTTON_PRESSED: Color(0.243, 0.275, 0.333, 1.0),
	Slot.BUTTON_TEXT: Color(0.961, 0.969, 0.980, 1.0),
	Slot.BUTTON_SELECTED: Color(0.145, 0.345, 0.490, 1.0),
	Slot.TOOLBAR_BG: Color(0.059, 0.067, 0.082, 1.0),
	Slot.RULER_BG: Color(0.047, 0.055, 0.067, 1.0),
	Slot.CANVAS_BG: Color(0.059, 0.067, 0.082, 1.0),
	Slot.ARBOARD_BG: Color(1, 1, 1, 1),
	Slot.INPUT_BG: Color(0.090, 0.102, 0.125, 1.0),
	Slot.INPUT_HOVER: Color(0.165, 0.188, 0.227, 1.0),
	Slot.INPUT_FOCUS: Color(0.067, 0.078, 0.098, 1.0),
	Slot.INPUT_BORDER: Color(0.329, 0.369, 0.439, 1.0),
	Slot.SCROLLBAR_BG: Color(0, 0, 0, 0.28),
	Slot.SCROLLBAR_GRAB: Color(0.48, 0.54, 0.64, 1.0),
	Slot.WIDGET_BG: Color(0.114, 0.125, 0.149, 1.0),
	Slot.BORDER: Color(0.290, 0.318, 0.376, 1.0), # #4A5160
	Slot.BORDER_STRONG: Color(0.408, 0.451, 0.529, 1.0), # #687387
	Slot.TEXT_SECONDARY: Color(0.776, 0.808, 0.859, 1.0),
	Slot.TEXT_MUTED: Color(0.580, 0.620, 0.686, 1.0),
	Slot.TEXT_DISABLED: Color(0.392, 0.427, 0.486, 1.0),
	Slot.ICON_PRIMARY: Color(0.961, 0.969, 0.980, 1.0),
	Slot.ICON_MUTED: Color(0.600, 0.643, 0.710, 1.0),
	Slot.SURFACE_RAISED: Color(0.165, 0.184, 0.224, 1.0),
	Slot.ACCENT_SOFT: Color(0.337, 0.706, 0.914, 0.22),
}

# ============================================================================
#      TOKENS — ACCESIBILIDAD: ALTO CONTRASTE CLARO (BAJA VISIÓN)
# ============================================================================

const HIGH_CONTRAST_LIGHT_PALETTE: Dictionary = {
	Slot.PANEL_BG: Color(1.0, 1.0, 1.0, 1.0), # #FFFFFF
	Slot.PANEL_SURFACE: Color(0.980, 0.980, 0.980, 1.0),
	Slot.PANEL_TEXT: Color(0.0, 0.0, 0.0, 1.0), # #000000
	Slot.ACCENT: Color(0.0, 0.267, 0.800, 1.0), # #0044CC WCAG AAA
	Slot.ACCENT_HOVER: Color(0.0, 0.200, 0.650, 1.0),
	Slot.AFFIRMATIVE: Color(0.0, 0.460, 0.300, 1.0),
	Slot.NEGATIVE: Color(0.760, 0.220, 0.0, 1.0),
	Slot.WARNING: Color(0.700, 0.440, 0.0, 1.0),
	Slot.BUTTON_BG: Color(1.0, 1.0, 1.0, 1.0),
	Slot.BUTTON_HOVER: Color(0.880, 0.910, 0.980, 1.0),
	Slot.BUTTON_PRESSED: Color(0.780, 0.840, 0.960, 1.0),
	Slot.BUTTON_TEXT: Color(0.0, 0.0, 0.0, 1.0),
	Slot.BUTTON_SELECTED: Color(0.760, 0.840, 1.0, 1.0),
	Slot.TOOLBAR_BG: Color(1.0, 1.0, 1.0, 1.0),
	Slot.RULER_BG: Color(0.940, 0.940, 0.940, 1.0),
	Slot.CANVAS_BG: Color(0.900, 0.900, 0.900, 1.0),
	Slot.ARBOARD_BG: Color(1, 1, 1, 1),
	Slot.INPUT_BG: Color(1.0, 1.0, 1.0, 1.0),
	Slot.INPUT_HOVER: Color(0.930, 0.950, 0.990, 1.0),
	Slot.INPUT_FOCUS: Color(1.0, 1.0, 1.0, 1.0),
	Slot.INPUT_BORDER: Color(0.100, 0.100, 0.100, 1.0), # #1A1A1A
	Slot.SCROLLBAR_BG: Color(0, 0, 0, 0.10),
	Slot.SCROLLBAR_GRAB: Color(0.15, 0.15, 0.15, 0.80),
	Slot.WIDGET_BG: Color(1, 1, 1, 1),
	Slot.BORDER: Color(0.180, 0.180, 0.180, 1.0), # #2E2E2E
	Slot.BORDER_STRONG: Color(0.0, 0.0, 0.0, 1.0), # #000000
	Slot.TEXT_SECONDARY: Color(0.120, 0.120, 0.120, 1.0),
	Slot.TEXT_MUTED: Color(0.240, 0.240, 0.240, 1.0),
	Slot.TEXT_DISABLED: Color(0.450, 0.450, 0.450, 1.0),
	Slot.ICON_PRIMARY: Color(0.0, 0.0, 0.0, 1.0),
	Slot.ICON_MUTED: Color(0.180, 0.180, 0.180, 1.0),
	Slot.SURFACE_RAISED: Color(0.910, 0.935, 0.985, 1.0),
	Slot.ACCENT_SOFT: Color(0.0, 0.267, 0.800, 0.18),
}

# ============================================================================
#                       CATÁLOGO DE TEMAS DISPONIBLES
# ============================================================================

const THEMES: Dictionary = {
	"light": LIGHT_PALETTE,
	"blanco": LIGHT_PALETTE,
	"godot_blue": GODOT_BLUE_PALETTE,
	"blender_gray": BLENDER_GRAY_PALETTE,
	"dark": DARK_PALETTE,
	"dark_contrast": DARK_CONTRAST_PALETTE,
	"colorblind_light": COLORBLIND_LIGHT_PALETTE,
	"colorblind_dark": COLORBLIND_DARK_PALETTE,
	"high_contrast_light": HIGH_CONTRAST_LIGHT_PALETTE,
}

const THEME_LABELS: Dictionary = {
	"light": "Blanco",
	"godot_blue": "Azul Godot Engine",
	"blender_gray": "Gris de Blender",
	"dark": "Dark",
	"dark_contrast": "Dark Contraste",
	"colorblind_light": "Daltonismo · Claro (Okabe-Ito)",
	"colorblind_dark": "Daltonismo · Oscuro (Okabe-Ito)",
	"high_contrast_light": "Alto Contraste · Claro",
}

var current_mode: String = "light"
var _overrides: Dictionary = {}

func _ready() -> void:
	_load_overrides()
	_apply(_leer_modo_guardado())
	# UX-17: ningún ColorPickerButton abre el ColorPicker genérico de Godot;
	# todos abren el selector de color de Vectopen (TextColorPopover).
	get_tree().node_added.connect(_on_node_added)

## Re-estilar un panel al cambiar el tema SOLO si se ve; si está oculto, al
## mostrarse (2026-12-14: los paneles ocultos se llevaban casi 1 s de cada
## cambio de tema o de color). Uso: `tm.connect_lazy(self, _apply_theme)`.
func connect_lazy(node: CanvasItem, restyle: Callable) -> void:
	if not is_instance_valid(node):
		return
	var holder: Array = []
	var f := func(_m) -> void:
		if not is_instance_valid(node):
			# el panel ya no existe: la conexión se quita sola
			if theme_changed.is_connected(holder[0]):
				theme_changed.disconnect(holder[0])
			return
		if node.is_visible_in_tree():
			restyle.call()
		else:
			node.set_meta("_theme_dirty", true)
	holder.append(f)
	theme_changed.connect(f)
	node.visibility_changed.connect(func() -> void:
		if node.get_meta("_theme_dirty", false) and node.is_visible_in_tree():
			node.set_meta("_theme_dirty", false)
			restyle.call())

func _on_node_added(n: Node) -> void:
	if n is ColorPickerButton and not n.has_meta("keep_godot_picker"):
		_attach_vectopen_picker.call_deferred(n)
	elif n is CheckBox and not n.has_meta("toggle_left"):
		_toggle_to_right.call_deferred(n)

## Interruptores SIEMPRE a la derecha del texto (2026-12-14, petición del
## usuario): las casillas son interruptores en toda la app y Godot pone el
## icono a la izquierda. Diseño de derecha a izquierda + texto de izquierda a
## derecha + alineación «derecha» (en RTL se refleja): texto a la izquierda,
## interruptor a la derecha. `set_meta("toggle_left", true)` lo evita.
func _toggle_to_right(cb: CheckBox) -> void:
	if not is_instance_valid(cb) or cb.text.is_empty():
		return
	# en árabe todo al revés: texto a la derecha, interruptor a la izquierda
	# (salía el nombre en una punta y el interruptor en la contraria)
	var rtl := TextServerManager.get_primary_interface().is_locale_right_to_left(TranslationServer.get_locale())
	cb.layout_direction = Control.LAYOUT_DIRECTION_LTR if rtl else Control.LAYOUT_DIRECTION_RTL
	cb.text_direction = Control.TEXT_DIRECTION_RTL if rtl else Control.TEXT_DIRECTION_LTR
	cb.alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if not cb.is_in_group(TOGGLE_GROUP):
		cb.add_to_group(TOGGLE_GROUP)

const TOGGLE_GROUP := &"_toggle_right"

## Cambio de idioma en vivo: los interruptores ya puestos cambian de lado.
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_inside_tree():
		for cb in get_tree().get_nodes_in_group(TOGGLE_GROUP):
			_toggle_to_right(cb)

func _attach_vectopen_picker(cp: ColorPickerButton) -> void:
	if not is_instance_valid(cp) or cp.has_meta("text_color_popover"):
		return
	TextColorPopover.attach(cp, _picker_title(cp))

## Título del selector: el tooltip de la muestra o la etiqueta de su fila.
func _picker_title(cp: ColorPickerButton) -> String:
	if cp.tooltip_text.strip_edges() != "":
		return cp.tooltip_text
	var row := cp.get_parent()
	if row:
		for c in row.get_children():
			if c is Label and (c as Label).text.strip_edges() != "":
				return (c as Label).text
	return tr("Color")

func _leer_modo_guardado() -> String:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) == OK:
		var m := String(cfg.get_value("theme", "mode", "light"))
		if THEMES.has(m):
			return m
	return "light"

func set_mode(mode: String) -> void:
	var normalized_mode := "light" if mode == "blanco" else mode
	if normalized_mode == current_mode:
		return
	if not THEMES.has(normalized_mode):
		push_warning("ThemeManager: modo no reconocido '%s'" % mode)
		return
	_apply(normalized_mode)
	var cfg := ConfigFile.new()
	cfg.load(CONFIG_PATH)
	cfg.set_value("theme", "mode", current_mode)
	cfg.save(CONFIG_PATH)

func toggle() -> void:
	set_mode("light" if is_dark() else "dark")


## Estilos de la barra de desplazamiento fina de Vectopen: pista
## transparente de 4 px (separada 10 px del contenido) y asa redondeada en gris del tema (claro sobre
## oscuro, oscuro sobre claro); un poco más marcada al pasar o arrastrar.
## La usan el tema global y los paneles que fijan la suya (FxUI, fuentes).
const SCROLL_GAP := 10
func scrollbar_styles(vertical: bool = true) -> Dictionary:
	var ink := Color.WHITE if is_dark() else Color.BLACK
	var mk := func(col: Color) -> StyleBoxFlat:
		var sb := StyleBoxFlat.new()
		sb.bg_color = col
		sb.set_corner_radius_all(2)
		sb.anti_aliasing = true
		if vertical:
			sb.content_margin_left = 2
			sb.content_margin_right = 2
			sb.content_margin_top = 12     # largo mínimo del asa
			sb.content_margin_bottom = 12
		else:
			sb.content_margin_top = 2
			sb.content_margin_bottom = 2
			sb.content_margin_left = 12
			sb.content_margin_right = 12
		return sb
	var track := StyleBoxFlat.new()
	track.bg_color = Color(0, 0, 0, 0)
	if vertical:
		track.content_margin_left = 2
		track.content_margin_right = 2
	else:
		track.content_margin_top = 2
		track.content_margin_bottom = 2
	return {
		"scroll": track, "scroll_focus": track,
		"grabber": mk.call(Color(ink, 0.28)),
		"grabber_highlight": mk.call(Color(ink, 0.45)),
		"grabber_pressed": mk.call(Color(ink, 0.58)),
	}

## Aplica la barra fina a una barra concreta (paneles con estilo propio).
func style_scrollbar(bar: ScrollBar) -> void:
	if bar == null:
		return
	var st := scrollbar_styles(bar is VScrollBar)
	for k in st:
		bar.add_theme_stylebox_override(k, st[k])

func is_dark() -> bool:
	return current_mode not in ["light", "blanco", "colorblind_light", "high_contrast_light"]

## Highlight for interactive states (selection, focus, drop targets): white on
## dark themes (blue reads poorly there), the accent blue on the light theme.
func get_interactive_color() -> Color:
	return Color.WHITE if is_dark() else get_color(Slot.ACCENT)

func get_available_themes() -> Dictionary:
	return THEME_LABELS

func get_color(slot: int) -> Color:
	if slot in _overrides:
		return _overrides[slot]
	var palette: Dictionary = THEMES.get(current_mode, DARK_PALETTE if is_dark() else LIGHT_PALETTE)
	return palette.get(slot, Color.MAGENTA)

func get_color_name(slot: int) -> String:
	return SLOT_NAMES.get(slot, "unknown")

func set_custom_color(slot: int, color: Color) -> void:
	_overrides[slot] = color
	_save_overrides()
	_reapply_current()
	color_slot_changed.emit(SLOT_NAMES.get(slot, ""), color)

func reset_custom_color(slot: int) -> void:
	_overrides.erase(slot)
	_save_overrides()
	_reapply_current()
	color_slot_changed.emit(SLOT_NAMES.get(slot, ""), _get_default(slot))

func reset_all_custom_colors() -> void:
	_overrides.clear()
	_save_overrides()
	_reapply_current()

func has_custom_color(slot: int) -> bool:
	return slot in _overrides

func get_all_slots() -> Array:
	return SLOT_NAMES.keys()

func get_slot_name(slot: int) -> String:
	return SLOT_NAMES.get(slot, "")

func _get_default(slot: int) -> Color:
	var palette: Dictionary = THEMES.get(current_mode, DARK_PALETTE if is_dark() else LIGHT_PALETTE)
	return palette.get(slot, Color.MAGENTA)

func _apply(mode: String) -> void:
	current_mode = mode
	_reapply_current()

func _reapply_current() -> void:
	_apply_theme_resource()
	theme_changed.emit(current_mode)
	if has_node("/root/GlobalEvents"):
		GlobalEvents.theme_changed.emit(current_mode)

## UX-15: el tema de la ventana raíz NO llega a la interfaz: entre medias hay
## un Node2D (CanvasRoot) y un CanvasLayer, que cortan la herencia de temas de
## Godot. Los controles sin estilo propio caían en el tema por defecto de
## Godot (barra gris translúcida con texto blanco). Los paneles que se
## «adoptan» reciben el tema de Vectopen directamente.
const UI_THEME_GROUP := "vectopen_ui_theme_root"
var ui_theme: Theme = null

## Los tooltips de controles dentro de un CanvasLayer no heredan el tema de la
## raíz (la capa corta la cadena) y salían con el gris por defecto de Godot:
## el estilo del tooltip va también al tema por defecto (último recurso).
func _apply_tooltip_fallback(theme: Theme) -> void:
	var d := ThemeDB.get_default_theme()
	if d == null:
		return
	# sin avisar a todos los controles en cada cambio (840 ms → nada)
	d.set_block_signals(true)
	d.set_stylebox("panel", "TooltipPanel", theme.get_stylebox("panel", "TooltipPanel"))
	for k in ["font_color", "font_shadow_color"]:
		d.set_color(k, "TooltipLabel", theme.get_color(k, "TooltipLabel"))
	d.set_font_size("font_size", "TooltipLabel", theme.get_font_size("font_size", "TooltipLabel"))
	if theme.has_font("font", "TooltipLabel"):
		d.set_font("font", "TooltipLabel", theme.get_font("font", "TooltipLabel"))
	d.set_block_signals(false)

func adopt(c: Control) -> void:
	if not is_instance_valid(c):
		return
	if not c.is_in_group(UI_THEME_GROUP):
		c.add_to_group(UI_THEME_GROUP)
	if ui_theme == null:
		ui_theme = _build_theme()
	c.theme = ui_theme

func _apply_theme_resource() -> void:
	var theme := _build_theme()
	if not theme:
		return
	ui_theme = theme
	get_tree().root.theme = theme
	# Los paneles que cuelgan de un CanvasLayer (Capas, Páginas, Recursos,
	# inspector, barras…) NO heredan el tema de la ventana: lo que no fijaban
	# a mano (color del texto / icono con el ratón encima, botón activado con
	# el ratón encima…) salía del tema por defecto de Godot, que es OSCURO:
	# texto e icono blancos sobre el gris claro del tema blanco. Se vuelca el
	# tema de Vectopen también sobre el de por defecto.
	# Solo los COLORES y el fondo de «activado + ratón encima» (con los
	# márgenes del de Godot): copiar el tema entero cambiaba márgenes y
	# tamaños de paneles que se apoyan en el de por defecto.
	var base := ThemeDB.get_default_theme()
	if base:
		# RENDIMIENTO (2026-12-14): cada set_* sobre el tema por defecto
		# avisaba a TODOS los controles (cientos de cambios → 25 s por cambio
		# de tema). Se bloquean los avisos durante la copia y se avisa UNA vez.
		base.set_block_signals(true)
		for t in theme.get_color_type_list():
			for c in theme.get_color_list(t):
				base.set_color(c, t, theme.get_color(c, t))
		# Fondos de los botones (normal, ratón encima, pulsado…): antes los
		# que no tenían estilo propio salían con el gris OSCURO de Godot en el
		# tema claro («Organizar en pliegos», pestañas al pulsar). Con los
		# márgenes del de Godot para no cambiar tamaños.
		for t in ["Button", "OptionButton", "MenuButton"]:
			for st in ["normal", "hover", "pressed", "hover_pressed", "disabled", "focus"]:
				var src_t: String = t if theme.has_stylebox(st, t) else "Button"
				if not theme.has_stylebox(st, src_t) or not base.has_stylebox(st if base.has_stylebox(st, t) else "normal", t):
					continue
				var sb := theme.get_stylebox(st, src_t).duplicate() as StyleBox
				var ref := base.get_stylebox(st if base.has_stylebox(st, t) else "normal", t)
				for side in [SIDE_LEFT, SIDE_TOP, SIDE_RIGHT, SIDE_BOTTOM]:
					sb.set_content_margin(side, ref.get_content_margin(side))
				base.set_stylebox(st, t, sb)
			# De derecha a izquierda (árabe) Godot usa los «_mirrored» de su tema
			# aunque el control tenga estilo propio: listas gris oscuro en el tema
			# claro. Sin ellos usa el estilo normal, que ya vale para los dos.
			for st in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
				if base.has_stylebox(st + "_mirrored", t):
					base.clear_stylebox(st + "_mirrored", t)
		# casillas = interruptores (toggle) en TODA la app, también en los
		# paneles que no heredan el tema
		for t in ["CheckBox", "CheckButton"]:
			for ic in ["checked", "unchecked"]:
				if theme.has_icon(ic, t):
					base.set_icon(ic, t, theme.get_icon(ic, t))
					if t == "CheckButton":   # árabe
						base.set_icon(ic + "_mirrored", t, theme.get_icon(ic, t))
		# barras de desplazamiento finas también en esos paneles, y separadas
		# del contenido (antes pegadas a los campos)
		base.set_constant("scrollbar_h_separation", "ScrollContainer", SCROLL_GAP)
		base.set_constant("scrollbar_v_separation", "ScrollContainer", SCROLL_GAP)
		for vertical in [true, false]:
			var st := scrollbar_styles(vertical)
			for k in st:
				base.set_stylebox(k, "VScrollBar" if vertical else "HScrollBar", st[k])
		_separators_as_space(base)
		base.set_block_signals(false)
	_apply_tooltip_fallback(theme)
	# un solo aviso, al final, para todos los controles
	get_tree().root.propagate_notification(Control.NOTIFICATION_THEME_CHANGED)
	for n in get_tree().get_nodes_in_group(UI_THEME_GROUP):
		if n is Control and is_instance_valid(n):
			(n as Control).theme = theme

# ============================================================================
#                        CONSTRUCCIÓN DEL THEME
# ============================================================================

const SEPARATOR_GAP := 8

static func _separators_as_space(t: Theme) -> void:
	for ty in ["HSeparator", "VSeparator"]:
		t.set_stylebox("separator", ty, StyleBoxEmpty.new())
		t.set_constant("separation", ty, SEPARATOR_GAP)

func _build_theme() -> Theme:
	var theme := Theme.new()
	theme.resource_name = "Vectopen Pro %s" % current_mode.capitalize()
	theme.default_font_size = 14
	# Fuente Inter (OFL, con contornos TrueType) — la usa todo el editor y los
	# WorldTextLabel del lienzo: así el text-to-shape (build_outline_path)
	# Sin tocar sus ajustes: es el MISMO recurso que usa FontCore en el lienzo
	# (sin MSDF, ver FontCore.setup_canvas_font). Antes aquí se le activaba
	# MSDF y ambos se pisaban según quién corriera último.
	var base_f = preload("res://assets/fonts/Inter-Regular.ttf")
	theme.default_font = base_f

	var panel_bg := get_color(Slot.PANEL_BG)
	var border := get_color(Slot.BORDER)
	var accent := get_color(Slot.ACCENT)
	var text_primary := get_color(Slot.PANEL_TEXT)
	var text_secondary := get_color(Slot.TEXT_SECONDARY)
	var text_disabled := get_color(Slot.TEXT_DISABLED)
	var affirmative := get_color(Slot.AFFIRMATIVE)
	var negative := get_color(Slot.NEGATIVE)

	# --- Paneles (12px, borde, sombra) ---
	var panel_sb := StyleBoxFlat.new()
	panel_sb.bg_color = panel_bg
	panel_sb.border_color = border
	panel_sb.set_border_width_all(1)
	panel_sb.set_corner_radius_all(12)
	theme.set_stylebox("panel", "Panel", panel_sb)
	theme.set_stylebox("panel", "PanelContainer", panel_sb)
	theme.set_stylebox("panel", "PopupMenu", panel_sb)

	# --- Botón estándar (6px, widget bg) ---
	theme.set_stylebox("normal", "Button", _flat(get_color(Slot.BUTTON_BG), 6, border))
	theme.set_stylebox("hover", "Button", _flat(get_color(Slot.BUTTON_HOVER), 6, border))
	theme.set_stylebox("pressed", "Button", _flat(get_color(Slot.BUTTON_PRESSED), 6, border))
	theme.set_stylebox("focus", "Button", _flat(Color(0, 0, 0, 0), 6, accent))
	theme.set_stylebox("disabled", "Button", _flat(get_color(Slot.BUTTON_BG), 6, border))
	# activado (toggle) con el ratón encima: antes caía en el de Godot (gris
	# oscuro con texto blanco) también en el tema claro
	theme.set_stylebox("hover_pressed", "Button", _flat(_hover(get_color(Slot.BUTTON_PRESSED)), 6, border))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		theme.set_color(c, "Button", text_primary)
	theme.set_color("font_disabled_color", "Button", text_disabled)
	var icon_primary := get_color(Slot.ICON_PRIMARY)
	var icon_muted := get_color(Slot.ICON_MUTED)
	theme.set_color("icon_normal_color", "Button", icon_primary)
	theme.set_color("icon_hover_color", "Button", text_primary)
	# activo = icono en su color, no azul (en oscuro se teñía de azul)
	theme.set_color("icon_pressed_color", "Button", icon_primary)
	theme.set_color("icon_hover_pressed_color", "Button", icon_primary)
	theme.set_color("icon_focus_color", "Button", icon_primary)
	theme.set_color("icon_disabled_color", "Button", icon_muted)
	theme.set_font_size("font_size", "Button", 13)

	# --- Botón afirmativo (verde semántico) ---
	var aff_sb := _flat(affirmative, 6, affirmative)
	theme.set_stylebox("normal", "AffirmativeButton", aff_sb)
	theme.set_stylebox("hover", "AffirmativeButton", _flat(_hover(affirmative), 6, affirmative))
	theme.set_stylebox("pressed", "AffirmativeButton", _flat(_pressed(affirmative), 6, affirmative))
	theme.set_stylebox("focus", "AffirmativeButton", _flat(Color(0, 0, 0, 0), 6, affirmative))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		theme.set_color(c, "AffirmativeButton", Color.WHITE)
	theme.set_font_size("font_size", "AffirmativeButton", 13)

	# --- Botón negativo (rojo semántico) ---
	theme.set_stylebox("normal", "NegativeButton", _flat(negative, 6, negative))
	theme.set_stylebox("hover", "NegativeButton", _flat(_hover(negative), 6, negative))
	theme.set_stylebox("pressed", "NegativeButton", _flat(_pressed(negative), 6, negative))
	theme.set_stylebox("focus", "NegativeButton", _flat(Color(0, 0, 0, 0), 6, negative))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		theme.set_color(c, "NegativeButton", Color.WHITE)
	theme.set_font_size("font_size", "NegativeButton", 13)

	# --- Inputs (6px, foco con anillo accent) ---
	var input_sb := _flat(get_color(Slot.INPUT_BG), 6, get_color(Slot.INPUT_BORDER))
	var input_focus := _flat(get_color(Slot.INPUT_BG), 6, accent)
	input_focus.shadow_color = Color(accent.r, accent.g, accent.b, 0.25)
	input_focus.shadow_size = 4
	theme.set_stylebox("normal", "LineEdit", input_sb)
	theme.set_stylebox("focus", "LineEdit", input_focus)
	theme.set_color("font_color", "LineEdit", text_primary)
	theme.set_color("caret_color", "LineEdit", text_primary)
	theme.set_color("placeholder_font_color", "LineEdit", text_secondary)
	theme.set_color("font_placeholder_color", "LineEdit", text_secondary)
	theme.set_color("font_uneditable_color", "LineEdit", text_secondary)
	theme.set_color("selection_color", "LineEdit", Color(accent.r, accent.g, accent.b, 0.3))
	theme.set_stylebox("read_only", "LineEdit", _flat(get_color(Slot.PANEL_SURFACE), 6, get_color(Slot.INPUT_BORDER)))
	theme.set_font_size("font_size", "LineEdit", 13)

	# --- Etiquetas / ventanas ---
	theme.set_color("font_color", "Label", text_primary)
	theme.set_color("font_color", "Window", text_primary)
	# Ventanas incrustadas (pestañas flotantes de Pro, Inspector flotante):
	# antes la barra de título era la de Godot (gris oscuro y texto blanco).
	var title_h := 28
	var win := _flat(get_color(Slot.SURFACE_RAISED), 8, border)
	win.expand_margin_left = 1
	win.expand_margin_right = 1
	win.expand_margin_bottom = 1
	win.expand_margin_top = title_h
	win.shadow_color = Color(0, 0, 0, 0.25 if is_dark() else 0.12)
	win.shadow_size = 12
	theme.set_stylebox("embedded_border", "Window", win)
	var win_off := win.duplicate() as StyleBoxFlat
	win_off.bg_color = get_color(Slot.PANEL_BG)
	theme.set_stylebox("embedded_unfocused_border", "Window", win_off)
	theme.set_constant("title_height", "Window", title_h)
	theme.set_color("title_color", "Window", text_primary)
	theme.set_font_size("title_font_size", "Window", 12)
	if ResourceLoader.exists("res://icon/UI/close.svg"):
		theme.set_icon("close", "Window", ProUIStyle.icon("res://icon/UI/close.svg", text_secondary, 14))
		theme.set_icon("close_pressed", "Window", ProUIStyle.icon("res://icon/UI/close.svg", accent, 14))

	# --- Popups ---
	theme.set_color("font_color", "PopupMenu", text_primary)
	# elemento resaltado: gris neutro (como el resto de Vectopen), no azul
	theme.set_color("font_hover_color", "PopupMenu", text_primary)
	theme.set_color("font_accelerator_color", "PopupMenu", text_secondary)
	theme.set_color("font_disabled_color", "PopupMenu", text_disabled)
	theme.set_color("font_separator_color", "PopupMenu", border)
	theme.set_stylebox("hover", "PopupMenu", _flat(get_color(Slot.BUTTON_HOVER), 4, Color(0, 0, 0, 0)))

	# --- OptionButton --- (margen interior: el texto no toca el borde)
	theme.set_stylebox("normal", "OptionButton", _pad(_flat(get_color(Slot.INPUT_BG), 4, border)))
	theme.set_stylebox("hover", "OptionButton", _pad(_flat(get_color(Slot.INPUT_HOVER), 4, border)))
	theme.set_stylebox("pressed", "OptionButton", _pad(_flat(get_color(Slot.BUTTON_PRESSED), 4, accent)))
	theme.set_stylebox("focus", "OptionButton", _pad(_flat(Color(0, 0, 0, 0), 4, accent)))
	theme.set_stylebox("disabled", "OptionButton", _pad(_flat(get_color(Slot.INPUT_BG), 4, border)))
	theme.set_stylebox("hover_pressed", "OptionButton", _pad(_flat(get_color(Slot.INPUT_HOVER), 4, accent)))
	for c in ["font_color", "font_hover_color", "font_pressed_color", "font_hover_pressed_color", "font_focus_color"]:
		theme.set_color(c, "OptionButton", text_primary)
	theme.set_color("icon_hover_color", "OptionButton", text_primary)
	theme.set_color("font_disabled_color", "OptionButton", text_disabled)
	theme.set_color("icon_normal_color", "OptionButton", text_secondary)


	# --- Árbol ---
	theme.set_color("font_color", "Tree", text_primary)
	theme.set_color("font_selected_color", "Tree", text_primary)
	theme.set_color("selected_color", "Tree", Color(accent.r, accent.g, accent.b, 0.25))
	theme.set_color("hover_color", "Tree", Color(1, 1, 1, 0.06) if is_dark() else Color(0, 0, 0, 0.04))
	theme.set_stylebox("panel", "Tree", _flat(Color(0, 0, 0, 0), 0, Color(0, 0, 0, 0)))
	theme.set_font_size("font_size", "Tree", 13)

	# --- Scrollbars ---
	theme.set_constant("scrollbar_h_separation", "ScrollContainer", SCROLL_GAP)
	theme.set_constant("scrollbar_v_separation", "ScrollContainer", SCROLL_GAP)
	# Barras FINAS (6 px) y del mismo color en toda la app (2026-12-14). Antes
	# se escribía "grab"/"grab_highlight", que ScrollBar no usa (se llaman
	# grabber…): salía la barra gruesa de Godot y cada panel ponía la suya.
	for vertical in [true, false]:
		var st := scrollbar_styles(vertical)
		var tn := "VScrollBar" if vertical else "HScrollBar"
		for k in st:
			theme.set_stylebox(k, tn, st[k])

	# --- Tooltips (todos los modos): cápsula negra, texto blanco en negrita y
	# borde fino blanco (se distingue igual en tema claro y oscuro) ---
	var tip := StyleBoxFlat.new()
	tip.bg_color = Color(0.03, 0.03, 0.04, 0.97)
	tip.set_corner_radius_all(10)
	tip.border_color = Color(1, 1, 1, 0.9)
	tip.set_border_width_all(1)
	tip.content_margin_left = 12
	tip.content_margin_right = 12
	tip.content_margin_top = 6
	tip.content_margin_bottom = 7
	tip.shadow_color = Color(0, 0, 0, 0.35)
	tip.shadow_size = 8
	tip.shadow_offset = Vector2(1, 3)
	theme.set_stylebox("panel", "TooltipPanel", tip)
	theme.set_color("font_color", "TooltipLabel", Color.WHITE)
	theme.set_color("font_shadow_color", "TooltipLabel", Color(0, 0, 0, 0))
	theme.set_font_size("font_size", "TooltipLabel", 14)
	var tip_font := load("res://assets/fonts/Inter-Bold.ttf") as Font
	if tip_font:
		theme.set_font("font", "TooltipLabel", tip_font)

	# --- CheckButton / CheckBox: toggle elegante ---
	# el MISMO interruptor que los paneles de herramientas (colores del tema;
	# el PNG apagado era casi negro)
	var TPS = load("res://script_gdscript/ui/components/tool_panel_style.gd")
	var toggle_on: Texture2D = TPS._switch_tex(true)
	var toggle_off: Texture2D = TPS._switch_tex(false)
	if toggle_on and toggle_off:
		theme.set_icon("checked", "CheckButton", toggle_on)
		theme.set_icon("unchecked", "CheckButton", toggle_off)
		# casilla con texto: el interruptor compacto (no hace la fila más alta)
		theme.set_icon("checked", "CheckBox", TPS._switch_tex(true, Vector2i(26, 16)))
		theme.set_icon("unchecked", "CheckBox", TPS._switch_tex(false, Vector2i(26, 16)))

	# Las clases hijas de Button que el tema de Godot define aparte (su texto
	# es blanco): con los colores de Button para que no salgan blancas al
	# pasar el ratón en el tema claro (ver _apply_theme_resource).
	for t in ["CheckBox", "CheckButton", "MenuButton", "LinkButton", "ColorPickerButton"]:
		for c in theme.get_color_list("Button"):
			if not theme.has_color(c, t):
				theme.set_color(c, t, theme.get_color(c, "Button"))
	# Sin líneas separadoras (diseño limpio, 2026-12-14): un separador es
	# solo aire. Los de los menús desplegables (PopupMenu) no cambian.
	_separators_as_space(theme)
	return theme

func _load_sized(path: String, width: int, height: int) -> Texture2D:
	if not ResourceLoader.exists(path):
		return null
	var tex: Texture2D = load(path)
	var img := tex.get_image()
	if not img:
		return null
	img.resize(width, height, Image.INTERPOLATE_BILINEAR)
	return ImageTexture.create_from_image(img)

var _stencil_cache: Dictionary = {}

## Convierte un icono (típicamente SVG negro) en una textura blanca con alfa (1, 1, 1, a).
## Esto permite que modulate o icon_*_color lo tiñan correctamente al color del tema.
func make_white_icon(tex: Texture2D, target_size: int = 0) -> Texture2D:
	if tex == null:
		return null
	var clave := "%s_%d" % [str(tex.get_rid()), target_size]
	if _stencil_cache.has(clave):
		return _stencil_cache[clave]
	var img := tex.get_image()
	if img == null:
		return tex
	img = img.duplicate()
	img.convert(Image.FORMAT_RGBA8)
	if target_size > 0 and (img.get_width() != target_size or img.get_height() != target_size):
		img.resize(target_size, target_size, Image.INTERPOLATE_LANCZOS)
	for y in img.get_height():
		for x in img.get_width():
			var a := img.get_pixel(x, y).a
			if a > 0.0:
				img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	var out: Texture2D = ImageTexture.create_from_image(img)
	# Keep a trace of the source file (the stencil has no resource_path)
	out.resource_name = tex.resource_path if tex.resource_path != "" else tex.resource_name
	_stencil_cache[clave] = out
	return out

func _flat(color: Color, radius: int, border_color: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = color
	if radius > 0:
		sb.set_corner_radius_all(radius)
	if border_color.a > 0:
		sb.border_color = border_color
		sb.set_border_width_all(1)
	return sb

## Margen interior de campos (desplegables): 8 px a la izquierda, 6 a la
## derecha (la flecha ya trae su sitio), 2 arriba y abajo.
func _pad(sb: StyleBoxFlat) -> StyleBoxFlat:
	sb.content_margin_left = 8
	sb.content_margin_right = 6
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	return sb

func _hover(color: Color) -> Color:
	if is_dark():
		return color.lightened(0.12)
	return color.darkened(0.08)

func _pressed(color: Color) -> Color:
	if is_dark():
		return color.lightened(0.02)
	return color.darkened(0.15)

func get_button_stylebox(state: String = "normal", is_selected: bool = false, corner_radius: int = 4) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.set_corner_radius_all(corner_radius)
	var border_col := get_color(Slot.BORDER)
	var accent_col := get_color(Slot.ACCENT)
	
	if is_selected:
		sb.bg_color = get_color(Slot.BUTTON_SELECTED)
		sb.border_color = accent_col
		sb.set_border_width_all(1)
	else:
		match state:
			"normal":
				sb.bg_color = get_color(Slot.BUTTON_BG)
				sb.border_color = border_col
				sb.set_border_width_all(1)
			"hover":
				sb.bg_color = get_color(Slot.BUTTON_HOVER)
				sb.border_color = border_col
				sb.set_border_width_all(1)
			"pressed":
				sb.bg_color = get_color(Slot.BUTTON_PRESSED)
				sb.border_color = accent_col
				sb.set_border_width_all(1)
			"disabled":
				sb.bg_color = get_color(Slot.BUTTON_BG)
				sb.border_color = border_col
				sb.set_border_width_all(1)
	return sb

func style_button(btn: Button, is_selected: bool = false, corner_radius: int = 4) -> void:
	if not is_instance_valid(btn):
		return
	var text_col: Color = Color.WHITE if is_selected else get_color(Slot.PANEL_TEXT)
	btn.add_theme_color_override("font_color", text_col)
	btn.add_theme_color_override("font_hover_color", text_col)
	btn.add_theme_color_override("font_pressed_color", text_col)
	btn.add_theme_color_override("font_focus_color", text_col)
	btn.add_theme_color_override("font_disabled_color", get_color(Slot.TEXT_DISABLED))
	
	var icon_col: Color = Color.WHITE if is_selected else get_color(Slot.ICON_PRIMARY)
	btn.add_theme_color_override("icon_normal_color", icon_col)
	btn.add_theme_color_override("icon_hover_color", Color.WHITE if is_selected else get_color(Slot.PANEL_TEXT))
	btn.add_theme_color_override("icon_pressed_color", get_color(Slot.ACCENT))
	btn.add_theme_color_override("icon_focus_color", icon_col)
	btn.add_theme_color_override("icon_disabled_color", get_color(Slot.ICON_MUTED))

	btn.add_theme_stylebox_override("normal", get_button_stylebox("normal", is_selected, corner_radius))
	btn.add_theme_stylebox_override("hover", get_button_stylebox("hover", is_selected, corner_radius))
	btn.add_theme_stylebox_override("pressed", get_button_stylebox("pressed", is_selected, corner_radius))
	btn.add_theme_stylebox_override("disabled", get_button_stylebox("disabled", is_selected, corner_radius))

# ============================================================================
#                           PERSISTENCIA DE OVERRIDES
# ============================================================================

func _save_overrides() -> void:
	var cfg := ConfigFile.new()
	cfg.load(CONFIG_PATH)   # preserva [theme] mode= y demás secciones
	if cfg.has_section("colors"):
		cfg.erase_section("colors")
	for slot in _overrides:
		cfg.set_value("colors", str(slot), _overrides[slot])
	cfg.save(CONFIG_PATH)

func _load_overrides() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CONFIG_PATH) != OK:
		return
	if not cfg.has_section("colors"):
		return
	for slot_str in cfg.get_section_keys("colors"):
		var slot := int(slot_str)
		_overrides[slot] = cfg.get_value("colors", slot_str)
