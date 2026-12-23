use godot::builtin::{Rect2, Rid, Vector2};
use godot::global::HorizontalAlignment;
use godot::classes::{Font, FontVariation, TextParagraph, TextServerManager};
use godot::prelude::*;

use crate::vector_glyph::draw_glyph;
use crate::model::{
    ContentBounds, FrameBounds, HAlign, TabKind, TextDocument, TextFrame, TextStyle, VerticalAlignment,
};

/// Fuentes reales por estilo para los runs (las da FontCore vía
/// VectorRichText.set_style_fonts). None = sintetizar ese estilo.
#[derive(Default, Clone)]
pub struct StyleFonts {
    pub bold: Option<Gd<Font>>,
    pub italic: Option<Gd<Font>>,
    pub bold_italic: Option<Gd<Font>>,
    /// Fuentes REALES por peso (100..900) en redonda y cursiva
    /// (VectorRichText.set_weight_fonts). Peso base del texto: los runs con
    /// weight 400 sin negrita usan la base.
    pub roman_w: std::collections::HashMap<i32, Gd<Font>>,
    pub italic_w: std::collections::HashMap<i32, Gd<Font>>,
    pub base_weight: i32,
    /// Fuentes de OTRAS familias para tramos con su propia fuente
    /// (familia, peso, cursiva) → fuente real (las registra FontCore).
    pub families: std::collections::HashMap<(String, i32, bool), Gd<Font>>,
}

impl StyleFonts {
    /// Peso efectivo de un run: weight (400 = "el de la base"), y la
    /// negrita lo sube al menos a 700. Redondeado a centenas 100..900.
    pub fn effective_weight(&self, style: &TextStyle) -> i32 {
        let base = if self.base_weight > 0 { self.base_weight } else { 400 };
        let mut w = if (style.weight - 400.0).abs() < 0.5 { base } else { style.weight.round() as i32 };
        if style.bold {
            w = w.max(700);
        }
        (((w as f32) / 100.0).round() as i32 * 100).clamp(100, 900)
    }
}

#[derive(Clone, Debug)]
pub struct LineInfo {
    pub char_start: usize,
    pub char_end: usize,
    pub rect: Rect2,
    pub ascent: f32,
    pub descent: f32,
    pub line_rid: Rid,
    /// Primer carácter del bloque formado (los índices dentro de `line_rid`
    /// empiezan ahí). 0 cuando todo el texto es un solo bloque.
    pub base: usize,
    /// Marca de lista: toda ella lleva el estilo del carácter `base`.
    pub marker: bool,
}

/// Línea ya formada, antes de colocarla.
struct RawLine {
    rid: Rid,
    size: Vector2,
    ascent: f32,
    descent: f32,
    start: usize,
    end: usize,
    base: usize,
    /// Desplazamiento de la primera línea del párrafo (sangría / francesa).
    shift: f32,
    /// Espacio extra encima (entre párrafos).
    gap: f32,
    /// Marca de lista a su izquierda (índice en las marcas formadas).
    marker: Option<usize>,
}

/// Letra capital ya formada.
struct DropCap {
    tp: Gd<TextParagraph>,
    lines: usize,
    width: f32,
    gap: f32,
    /// Primer carácter del texto que sigue a la capital.
    body: usize,
    size: f32,
    pitch: f32,
}

pub struct LayoutEngine {
    pub is_paragraph: bool,
    pub frame: TextFrame,
    pub frame_size: Vector2,
    pub content_size: Vector2,
    pub vert_offset: f32,
    pub lines: Vec<LineInfo>,
    /// Marcas de lista (viñetas, números): se dibujan pero NO son texto (ni
    /// cursor, ni selección, ni clic).
    pub markers: Vec<LineInfo>,
    pub marker_texts: Vec<String>,
    /// Ancho reservado a la marca (0 sin lista) y si va a la derecha.
    pub list_width: f32,
    pub list_rtl: bool,
    /// Letra capital: es texto (cursor, selección), pero va aparte de `lines`
    /// porque ocupa el alto de varias. Con su tamaño de letra.
    pub cap: Option<LineInfo>,
    pub cap_size: f32,
    /// Relleno de cada tabulador que lo lleva (carácter → relleno) y sangría
    /// desde la que se miden las paradas.
    tab_leaders: std::collections::HashMap<usize, char>,
    tab_edge: f32,
    pub paragraphs: Vec<Gd<TextParagraph>>,
    pub is_overset: bool,
    /// Párrafos formados por separado (sangría de 1.ª línea o espacio entre
    /// párrafos); si no, un único bloque como siempre.
    pub by_paragraph: bool,
    /// Dirección del texto: 0 automática (según la escritura), 1 izquierda →
    /// derecha, 2 derecha → izquierda (árabe, hebreo).
    pub direction: i32,
    /// Idioma (BCP-47: "es", "ar", "hi", "ja"…): forma de las letras.
    pub language: String,
    /// Funciones OpenType: [(etiqueta, valor)] — liga, smcp, onum, tnum…
    pub features: Vec<(String, i64)>,
    /// ESCRITURA VERTICAL (japonés, chino, coreano): letras de arriba abajo
    /// en columnas de derecha a izquierda. Cada salto de línea abre columna;
    /// en párrafos, también al llegar al alto del marco.
    pub vertical: bool,
    /// Vertical: origen (línea base) de cada glifo, en el MISMO orden en que
    /// draw / glyph_outlines recorren los glifos (línea → glifo → repetición).
    pub vglyph_pos: Vec<Vector2>,
    /// Vertical: primer índice de vglyph_pos de cada línea.
    pub vline_start: Vec<usize>,
    /// Vertical: celdas (rango de caracteres → rectángulo) para cursor,
    /// selección y clic.
    pub vcells: Vec<VCell>,
    /// Vertical: columnas (primer carácter, rectángulo) — también vacías.
    pub vcols: Vec<(usize, Rect2)>,
}

#[derive(Clone, Debug)]
pub struct VCell {
    pub start: usize,
    pub end: usize,
    pub rect: Rect2,
}

impl Default for LayoutEngine {
    fn default() -> Self {
        let frame = TextFrame::default();
        let frame_size = Vector2::new(frame.width, frame.height);
        Self {
            is_paragraph: false,
            frame,
            frame_size,
            content_size: Vector2::ZERO,
            vert_offset: 0.0,
            lines: Vec::new(),
            markers: Vec::new(),
            marker_texts: Vec::new(),
            list_width: 0.0,
            list_rtl: false,
            cap: None,
            cap_size: 0.0,
            tab_leaders: Default::default(),
            tab_edge: 0.0,
            paragraphs: Vec::new(),
            is_overset: false,
            by_paragraph: false,
            direction: 0,
            language: String::new(),
            features: Vec::new(),
            vertical: false,
            vglyph_pos: Vec::new(),
            vline_start: Vec::new(),
            vcells: Vec::new(),
            vcols: Vec::new(),
        }
    }
}

impl LayoutEngine {
    pub fn set_frame_size(&mut self, size: Vector2) {
        self.frame_size = size;
        self.frame.width = size.x;
        self.frame.height = size.y;
    }

    pub fn frame_bounds(&self) -> FrameBounds {
        FrameBounds {
            width: self.frame.width,
            height: self.frame.height,
        }
    }

    pub fn content_bounds(&self) -> ContentBounds {
        ContentBounds {
            width: self.content_size.x,
            height: self.content_size.y,
        }
    }
    /// Re-calcula la disposición tipográfica completa del documento
    pub fn reflow(&mut self, doc: &TextDocument, default_font: Option<Gd<Font>>, style_fonts: &StyleFonts) {
        self.lines.clear();
        self.markers.clear();
        self.marker_texts.clear();
        self.list_width = 0.0;
        self.cap = None;
        self.tab_leaders.clear();
        self.paragraphs.clear();
        self.vert_offset = 0.0;
        self.vglyph_pos.clear();
        self.vline_start.clear();
        self.vcells.clear();
        self.vcols.clear();
        self.by_paragraph = false;

        let font = match default_font {
            Some(f) => f,
            None => {
                self.content_size = Vector2::new(100.0, 30.0);
                return;
            }
        };

        if doc.text.is_empty() {
            let sample_h = 24.0 * 1.2;
            let pad_w = if self.is_paragraph { self.frame.padding_left + self.frame.padding_right } else { 0.0 };
            let pad_h = if self.is_paragraph { self.frame.padding_top + self.frame.padding_bottom } else { 0.0 };
            self.content_size = Vector2::new((pad_w + 20.0).max(20.0), (pad_h + sample_h).max(sample_h));
            self.is_overset = false;
            return;
        }

        // Configurar ancho de envoltura para párrafos considerando columnas y paddings
        // Vertical: sin ajuste horizontal (las columnas se cortan por alto).
        let mut ind_l = doc.para_style.indent_left.max(0.0);
        let mut ind_r = doc.para_style.indent_right.max(0.0);
        // Sangría de primera línea: negativa = francesa, sin salir del marco.
        let first = doc.para_style.indent_first.max(-ind_l);
        let doc_chars: Vec<char> = doc.text.chars().collect();
        // Lista: las marcas se forman antes, porque su ancho estrecha el texto.
        let marks = if self.vertical { Vec::new() } else { self.shape_markers(doc, &doc_chars, &font, style_fonts) };
        let has_list = self.list_width > 0.0;
        if self.list_rtl {
            ind_r += self.list_width;
        } else {
            ind_l += self.list_width;
        }
        let wrap_w = if self.vertical {
            -1.0
        } else if self.is_paragraph && self.frame.width > 20.0 {
            (self.frame.column_width() - ind_l - ind_r).max(20.0)
        } else {
            -1.0
        };
        let line_spacing = doc.para_style.line_spacing;

        let para_gap = doc.para_style.space_before.max(0.0) + doc.para_style.space_after.max(0.0);
        self.by_paragraph = !self.vertical && (first.abs() > 0.001 || para_gap > 0.001 || has_list);
        // Letra capital (en una lista no: el sitio es de la marca)
        let cap = if has_list { None } else { self.shape_drop_cap(doc, &doc_chars, &font, style_fonts, wrap_w) };
        let cap_rtl = cap.is_some() && self.starts_rtl(&doc_chars);
        let has_tabs = !self.vertical && doc_chars.contains(&'\t');
        self.by_paragraph |= cap.is_some() || has_tabs;
        self.tab_edge = if self.starts_rtl(&doc_chars) { ind_r } else { ind_l };

        let mut raw: Vec<RawLine> = Vec::new();
        if self.by_paragraph {
            let mut start = 0usize;
            let mut next_mark = 0usize;
            loop {
                let end = doc_chars[start..].iter().position(|&c| c == '\n').map_or(doc_chars.len(), |p| start + p);
                let gap = if start == 0 { 0.0 } else { para_gap };
                let at = raw.len();
                // Con capital, el primer párrafo empieza tras ella y sin sangría;
                // si es corto, los siguientes también la rodean.
                let mut lead = (0, 0.0);
                let (mut from, mut own) = (start, first);
                if let Some(c) = &cap {
                    lead = (c.lines.saturating_sub(raw.len()), c.width + c.gap);
                    if start == 0 {
                        from = c.body;
                        own = 0.0;
                    }
                }
                self.shape_paragraph(doc, &doc_chars, &font, style_fonts, from, end, wrap_w, own, lead, gap, &mut raw);
                if marks.get(next_mark).is_some_and(|m| m.0 == start) {
                    raw[at].marker = Some(next_mark);
                    next_mark += 1;
                }
                if end >= doc_chars.len() {
                    break;
                }
                start = end + 1;
            }
        } else {
            let tp = self.shape_range(doc, &doc_chars, &font, style_fonts, 0, doc_chars.len(), wrap_w, None);
            for l in 0..tp.get_line_count() {
                raw.push(Self::raw_line(&tp, l, 0));
            }
            self.paragraphs.push(tp);
        }

        // 1. Calcular altura acumulada y ancho máximo de las líneas
        let mut unaligned_total_h = 0.0;
        let mut max_line_w: f32 = 0.0;
        for l in &raw {
            max_line_w = max_line_w.max(l.size.x + l.shift.max(0.0) + self.list_width);
            unaligned_total_h += l.size.y + line_spacing + l.gap;
        }

        if let Some(c) = &cap {
            unaligned_total_h = f32::max(unaligned_total_h, c.lines as f32 * c.pitch);
        }

        // 2. Alineación vertical dentro del marco
        let content_avail_h = self.frame.content_height();
        self.vert_offset = if self.is_paragraph && unaligned_total_h < content_avail_h {
            match self.frame.vertical_alignment {
                VerticalAlignment::Center => ((content_avail_h - unaligned_total_h) * 0.5).max(0.0),
                VerticalAlignment::Bottom => (content_avail_h - unaligned_total_h).max(0.0),
                _ => 0.0,
            }
        } else {
            0.0
        };

        let base_x = if self.is_paragraph { self.frame.padding_left } else { 0.0 };
        let base_y = if self.is_paragraph { self.frame.padding_top + self.vert_offset } else { 0.0 };

        let num_cols = if self.is_paragraph { self.frame.columns.max(1) } else { 1 };
        let col_w = if self.is_paragraph { self.frame.column_width() } else { wrap_w };
        let col_gap = self.frame.column_gap;
        let col_avail_h = self.frame.content_height();

        let mut col_idx: u32 = 0;
        let mut cur_y = base_y;
        let mut has_column_overflow = false;

        for l in &raw {
            let h = l.size.y + line_spacing;
            // Al principio de una columna no se deja el espacio entre párrafos.
            let mut gap = if cur_y > base_y { l.gap } else { 0.0 };

            // En modo párrafo multi-columna, avanzar de columna cuando se supera la altura disponible
            if self.is_paragraph && num_cols > 1 && col_avail_h > 20.0 {
                if (cur_y + gap + h - base_y) > col_avail_h {
                    if col_idx + 1 < num_cols {
                        col_idx += 1;
                        cur_y = base_y;
                        gap = 0.0;
                    } else {
                        has_column_overflow = true;
                    }
                }
            }
            cur_y += gap;

            let col_x = base_x + (col_idx as f32) * (col_w + col_gap);
            // Hueco de la línea: columna menos sangrías y, en la primera línea
            // del párrafo, menos su sangría (a la derecha si el texto va de
            // derecha a izquierda).
            let rtl = self.direction == 2 || cap_rtl;
            let left = ind_l + if rtl { 0.0 } else { l.shift };
            let room = (col_w - ind_l - ind_r - l.shift - l.size.x).max(0.0);
            let align_x = match doc.para_style.align {
                HAlign::Center => left + room * 0.5,
                HAlign::Right => left + room,
                _ => left,
            };

            self.lines.push(LineInfo {
                char_start: l.start,
                char_end: l.end,
                rect: Rect2::new(Vector2::new(col_x + align_x, cur_y), Vector2::new(l.size.x, h)),
                ascent: l.ascent,
                descent: l.descent,
                line_rid: l.rid,
                base: l.base,
                marker: false,
            });
            if let Some((at, text, tp)) = l.marker.and_then(|m| marks.get(m)) {
                let size = tp.get_line_size(0);
                let ascent = tp.get_line_ascent(0);
                let mx = if self.list_rtl {
                    col_x + align_x + l.size.x + self.list_width - size.x
                } else {
                    col_x + align_x - self.list_width
                };
                self.markers.push(LineInfo {
                    char_start: *at,
                    char_end: *at,
                    rect: Rect2::new(Vector2::new(mx, cur_y + l.ascent - ascent), size),
                    ascent,
                    descent: tp.get_line_descent(0),
                    line_rid: tp.get_line_rid(0),
                    base: *at,
                    marker: true,
                });
                self.marker_texts.push(text.clone());
            }

            cur_y += h;
        }
        self.paragraphs.extend(marks.into_iter().map(|m| m.2));
        self.shape_leaders(doc, &font, style_fonts);
        if let (Some(c), Some(top)) = (cap, self.lines.first().map(|l| l.rect.position.y)) {
            // Apoyada en la línea base de la última línea que ocupa (si el
            // texto no llega, donde estaría).
            let reach = self.lines.get(c.lines - 1).filter(|l| l.rect.position.y > top);
            let base = reach.map_or(top + self.lines[0].ascent + (c.lines - 1) as f32 * c.pitch, |l| l.rect.position.y + l.ascent);
            let h = reach.map_or(c.lines as f32 * c.pitch, |l| l.rect.position.y + l.rect.size.y - top);
            let x = if cap_rtl { base_x + col_w - ind_r - c.width } else { base_x + ind_l };
            self.cap = Some(LineInfo {
                char_start: 0,
                char_end: c.body,
                rect: Rect2::new(Vector2::new(x, top), Vector2::new(c.width, h)),
                ascent: base - top,
                descent: (top + h - base).max(0.0),
                line_rid: c.tp.get_line_rid(0),
                base: 0,
                marker: false,
            });
            self.cap_size = c.size;
            self.paragraphs.push(c.tp);
        }

        let total_w = if self.is_paragraph {
            self.frame.width.max(max_line_w + self.frame.padding_left + self.frame.padding_right)
        } else {
            max_line_w.max(20.0)
        };
        let total_h = if self.is_paragraph {
            (unaligned_total_h + self.frame.padding_top + self.frame.padding_bottom).max(24.0)
        } else {
            cur_y.max(24.0)
        };
        self.content_size = Vector2::new(total_w, total_h);

        self.is_overset = if self.is_paragraph && self.frame.height > 10.0 {
            if num_cols > 1 {
                has_column_overflow || ((cur_y - base_y) > col_avail_h + 1.0)
            } else {
                (unaligned_total_h + self.frame.padding_top + self.frame.padding_bottom) > (self.frame.height + 1.0)
            }
        } else {
            false
        };

        if self.vertical {
            if let Some(tp) = self.paragraphs.first().cloned() {
                self.layout_vertical(&tp, line_spacing, doc);
            }
        }
    }

    /// Marcas de lista: (primer carácter del párrafo, texto, marca formada).
    /// Los párrafos en blanco no llevan marca ni gastan número. Deja en
    /// `list_width` el hueco que necesitan y en `list_rtl` el lado.
    fn shape_markers(&mut self, doc: &TextDocument, chars: &[char], font: &Gd<Font>, sf: &StyleFonts)
        -> Vec<(usize, String, Gd<TextParagraph>)> {
        let ps = &doc.para_style;
        let mut out = Vec::new();
        if ps.list_marker(1).is_empty() {
            return out;
        }
        self.list_rtl = self.starts_rtl(chars);
        let mut n = ps.list_start;
        let mut widest = 0.0f32;
        let mut em = 0.0f32;
        let mut start = 0usize;
        for par in chars.split(|&c| c == '\n') {
            if par.iter().any(|c| !c.is_whitespace()) && !(start == 0 && ps.list_continues) {
                let text = ps.list_marker(n);
                n += 1;
                let st = doc.get_style_at(start);
                let f = self.run_font(font, sf, &st);
                let mut tp = self.new_block(doc, -1.0);
                if self.list_rtl {
                    // «1.» solo no dice su dirección: el punto va a la izquierda
                    tp.set_direction(godot::classes::text_server::Direction::RTL);
                }
                tp.add_string_ex(&GString::from(text.as_str()), &f, st.font_size.round().max(4.0) as i32)
                    .language(self.language.as_str()).done();
                widest = widest.max(tp.get_line_size(0).x);
                em = em.max(st.font_size);
                out.push((start, text, tp));
            }
            start += par.len() + 1;
        }
        if em <= 0.0 {
            em = doc.get_style_at(0).font_size;
        }
        // La marca nunca pisa el texto, aunque se pida un hueco más estrecho.
        self.list_width = if ps.list_indent > 0.0 {
            ps.list_indent.max(widest + em * 0.15)
        } else {
            (widest + em * 0.45).max(em * 1.1).ceil()
        };
        out
    }

    /// Primer carácter que ya NO cabe en el marco (None = cabe todo). Misma
    /// cuenta que `is_overset`; la primera línea se queda siempre.
    pub fn first_overflow(&self) -> Option<usize> {
        if self.vertical {
            let avail = self.frame.width - self.frame.padding_left - self.frame.padding_right;
            let mut used = 0.0;
            for (i, (start, r)) in self.vcols.iter().enumerate() {
                used += r.size.x;
                if i > 0 && used > avail + 1.0 {
                    return Some(*start);
                }
            }
            return None;
        }
        let bottom = self.frame.padding_top + self.vert_offset + self.frame.content_height() + 1.0;
        self.lines.iter().skip(1).find(|l| l.rect.position.y + l.rect.size.y > bottom).map(|l| l.char_start)
    }

    fn raw_line(tp: &Gd<TextParagraph>, l: i32, base: usize) -> RawLine {
        let range = tp.get_line_range(l);
        RawLine {
            rid: tp.get_line_rid(l),
            size: tp.get_line_size(l),
            ascent: tp.get_line_ascent(l),
            descent: tp.get_line_descent(l),
            start: base + range.x.max(0) as usize,
            end: base + range.y.max(0) as usize,
            base,
            shift: 0.0,
            gap: 0.0,
            marker: None,
        }
    }

    /// Un párrafo (sin su salto de línea). TextParagraph usa un solo ancho
    /// para todas las líneas: cuando las primeras van más estrechas (sangría
    /// de primera línea, letra capital) se forman por tramos, cada uno con su
    /// ancho y desde donde se cortó el anterior. `lead` = (líneas junto a la
    /// capital, lo que se apartan).
    #[allow(clippy::too_many_arguments)]
    fn shape_paragraph(&mut self, doc: &TextDocument, chars: &[char], font: &Gd<Font>, sf: &StyleFonts,
        start: usize, end: usize, wrap_w: f32, first: f32, lead: (usize, f32), gap: f32, raw: &mut Vec<RawLine>) {
        let from = raw.len();
        if start == end {
            // Línea en blanco: mide como una letra, sin caracteres.
            let tp = self.shape_blank(doc, font, sf, start);
            let mut l = Self::raw_line(&tp, 0, start);
            l.size.x = 0.0;
            l.end = start;
            l.shift = first + if lead.0 > 0 { lead.1 } else { 0.0 };
            raw.push(l);
            self.paragraphs.push(tp);
        } else {
            let mut at = start;
            loop {
                let n = raw.len() - from;
                let own = if n == 0 { first } else { 0.0 };
                let shift = own + if n < lead.0 { lead.1 } else { 0.0 };
                // cuántas líneas seguidas comparten ese ancho
                let tabbed = !self.vertical && chars[at..end].contains(&'\t');
                let same = if tabbed || own.abs() > 0.001 {
                    1
                } else if n < lead.0 {
                    lead.0 - n
                } else {
                    usize::MAX
                };
                let w = if wrap_w > 0.0 { (wrap_w - shift).max(20.0) } else { wrap_w };
                let mut tp = self.shape_range(doc, chars, font, sf, at, end, w, None);
                if tabbed {
                    self.place_tabs(doc, chars, &mut tp, at, self.tab_edge + shift, w);
                }
                let count = tp.get_line_count().max(0) as usize;
                for l in 0..count.min(same) {
                    let mut line = Self::raw_line(&tp, l as i32, at);
                    line.shift = shift;
                    raw.push(line);
                }
                self.paragraphs.push(tp);
                if count <= same {
                    break;
                }
                let Some(last) = raw.last_mut() else { break };
                let mut rest = last.end;
                while rest < end && chars[rest] == ' ' {
                    rest += 1;
                }
                last.end = rest;
                if rest >= end || rest <= at {
                    break;
                }
                at = rest;
            }
        }
        if let Some(l) = raw.get_mut(from) {
            l.gap = gap;
        }
    }

    /// Tabuladores de la línea que empieza en `at` (a `x0` del borde de la
    /// columna y con `room` de ancho; < 0 = sin límite). TextParagraph solo
    /// sabe saltar a distancias fijas desde el tabulador anterior: se le da la
    /// que corresponde a cada uno según su parada y el texto que lleva detrás.
    fn place_tabs(&mut self, doc: &TextDocument, chars: &[char], tp: &mut Gd<TextParagraph>, at: usize, x0: f32, room: f32) {
        let Some(ts) = TextServerManager::singleton().get_primary_interface() else { return };
        let rid = tp.get_rid();
        let mut glyphs: Vec<(usize, f32)> = ts.shaped_text_get_glyphs(rid).iter_shared().map(|g| {
            let start = g.get("start").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(0).max(0) as usize;
            let adv = g.get("advance").and_then(|v| v.try_to::<f32>().ok()).unwrap_or(0.0);
            let rep = g.get("repeat").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(1).max(1);
            (at + start, adv * rep as f32)
        }).collect();
        if ts.shaped_text_get_inferred_direction(rid) == godot::classes::text_server::Direction::RTL {
            glyphs.reverse();
        }
        let is_tab = |c: usize| chars.get(c) == Some(&'\t');
        let limit = if room > 0.0 { x0 + room } else { f32::MAX };
        let every = (doc.get_style_at(0).font_size * 3.0).max(12.0);
        let mut out = PackedFloat32Array::new();
        let mut x = x0;
        let mut before = 0.0f32;
        for (i, &(c, adv)) in glyphs.iter().enumerate() {
            if !is_tab(c) {
                x += adv;
                before += adv;
                continue;
            }
            let after: Vec<(usize, f32)> = glyphs[i + 1..].iter().copied().take_while(|g| !is_tab(g.0)).collect();
            let width = |f: &dyn Fn(usize) -> bool| after.iter().filter(|g| f(g.0)).map(|g| g.1).sum::<f32>();
            let stop = doc.para_style.tabs.iter().find(|s| s.pos.min(limit) > x + 0.5);
            let target = match stop {
                Some(s) => s.pos.min(limit) - match s.kind {
                    TabKind::Left => 0.0,
                    TabKind::Center => width(&|_| true) * 0.5,
                    TabKind::Right => width(&|_| true),
                    TabKind::Decimal => {
                        let from = c + 1;
                        let to = chars[from..].iter().position(|&k| k == '\t' || k == '\n').map_or(chars.len(), |p| from + p);
                        let d = from + decimal_at(&chars[from..to], &self.language);
                        width(&|k| k < d)
                    }
                },
                None => ((x + 0.5) / every).floor() * every + every,
            };
            // si el texto no cabe antes de la parada, al menos un espacio fino
            let jump = (target - x).max(doc.get_style_at(c).font_size * 0.2);
            match stop.and_then(|s| s.leader) {
                Some(l) => self.tab_leaders.insert(c, l),
                None => self.tab_leaders.remove(&c),
            };
            out.push(before + jump);
            x += jump;
            before = 0.0;
        }
        if !out.is_empty() {
            use godot::classes::text_server::JustificationFlag;
            tp.tab_align(&out);
            // justificado: solo se estira lo que va tras el último tabulador
            let flags = tp.get_justification_flags() | JustificationFlag::AFTER_LAST_TAB;
            tp.set_justification_flags(flags);
        }
    }

    /// Trozos de una línea entre tabuladores, de izquierda a derecha:
    /// (inicio, fin, x, ancho). Vacío si no lleva ninguno.
    pub fn tab_parts(&self, line: &LineInfo) -> Vec<(usize, usize, f32, f32)> {
        let mut parts = Vec::new();
        let gaps = self.tab_gaps(line);
        if gaps.is_empty() {
            return parts;
        }
        let Some(ts) = TextServerManager::singleton().get_primary_interface() else { return parts };
        let mut x = line.rect.position.x;
        let mut cur: Option<(usize, usize, f32, f32)> = None;
        for g in ts.shaped_text_get_glyphs(line.line_rid).iter_shared() {
            let get = |k: &str| g.get(k).and_then(|v| v.try_to::<i64>().ok()).unwrap_or(0).max(0) as usize;
            let (a, b) = (line.base + get("start"), line.base + get("end"));
            let adv = g.get("advance").and_then(|v| v.try_to::<f32>().ok()).unwrap_or(0.0) * get("repeat").max(1) as f32;
            if gaps.iter().any(|t| t.0 == a) {
                parts.extend(cur.take());
            } else {
                let p = cur.get_or_insert((a, b, x, 0.0));
                p.0 = p.0.min(a);
                p.1 = p.1.max(b);
                p.3 += adv;
            }
            x += adv;
        }
        parts.extend(cur);
        parts
    }

    /// Huecos de los tabuladores de una línea: (carácter, x, ancho).
    fn tab_gaps(&self, line: &LineInfo) -> Vec<(usize, f32, f32)> {
        const TAB: i64 = 1 << 6;   // TextServer.GRAPHEME_IS_TAB
        let mut out = Vec::new();
        if !self.by_paragraph {
            return out;
        }
        let Some(ts) = TextServerManager::singleton().get_primary_interface() else { return out };
        let mut x = line.rect.position.x;
        for g in ts.shaped_text_get_glyphs(line.line_rid).iter_shared() {
            let get = |k: &str| g.get(k).and_then(|v| v.try_to::<i64>().ok()).unwrap_or(0);
            let adv = g.get("advance").and_then(|v| v.try_to::<f32>().ok()).unwrap_or(0.0) * get("repeat").max(1) as f32;
            if get("flags") & TAB != 0 {
                out.push((line.base + get("start").max(0) as usize, x, adv));
            }
            x += adv;
        }
        out
    }

    /// Relleno de los tabuladores (puntos de un índice…): se dibuja y se
    /// exporta como las marcas de lista, sin ser texto. Los puntos de todas
    /// las líneas caen en la misma rejilla.
    fn shape_leaders(&mut self, doc: &TextDocument, font: &Gd<Font>, sf: &StyleFonts) {
        if self.tab_leaders.is_empty() {
            return;
        }
        let mut new = Vec::new();
        for line in &self.lines {
            for (c, x, w) in self.tab_gaps(line) {
                let Some(&l) = self.tab_leaders.get(&c) else { continue };
                let st = doc.get_style_at(c);
                let f = self.run_font(font, sf, &st);
                let form = |n: usize| {
                    let mut tp = TextParagraph::new_gd();
                    tp.add_string(&GString::from(l.to_string().repeat(n).as_str()), &f, st.font_size.round().max(4.0) as i32);
                    tp
                };
                let step = form(20).get_line_size(0).x / 20.0;
                if step < 0.05 {
                    continue;
                }
                let pad = st.font_size * 0.15;
                let from = ((x + pad) / step).ceil();
                let n = (((x + w - pad) / step).floor() - from).clamp(0.0, 4000.0) as usize;
                if n == 0 {
                    continue;
                }
                let tp = form(n);
                let ascent = tp.get_line_ascent(0);
                new.push((LineInfo {
                    char_start: c,
                    char_end: c + 1,
                    rect: Rect2::new(Vector2::new(from * step, line.rect.position.y + line.ascent - ascent), tp.get_line_size(0)),
                    ascent,
                    descent: tp.get_line_descent(0),
                    line_rid: tp.get_line_rid(0),
                    base: c,
                    marker: true,
                }, l.to_string().repeat(n), tp));
            }
        }
        for (m, text, tp) in new {
            self.markers.push(m);
            self.marker_texts.push(text);
            self.paragraphs.push(tp);
        }
    }

    /// Letra capital del primer párrafo: forma sus letras al tamaño que hace
    /// que vayan de la altura de la 1.ª línea a la línea base de la última que
    /// ocupa. None si no hay (o no cabe con sentido).
    fn shape_drop_cap(&mut self, doc: &TextDocument, chars: &[char], font: &Gd<Font>, sf: &StyleFonts, wrap_w: f32)
        -> Option<DropCap> {
        let ps = &doc.para_style;
        let end = chars.iter().position(|&c| c == '\n').unwrap_or(chars.len());
        if ps.drop_cap < 2 || ps.list_continues || !self.is_paragraph || self.vertical || wrap_w <= 0.0
            || chars[..end].iter().all(|c| c.is_whitespace()) {
            return None;
        }
        let ts = TextServerManager::singleton().get_primary_interface()?;
        // Letras completas (con sus acentos o vocales); los signos de apertura
        // van con la letra y no cuentan. El árabe no se parte: palabra entera.
        let text: String = chars[..end].iter().collect();
        let breaks = ts.string_get_character_breaks(&GString::from(text.as_str()));
        let mut k = 0usize;
        let mut left = ps.drop_cap_chars.max(1);
        for b in breaks.as_slice() {
            let next = (*b).max(0) as usize;
            if next <= k || next > end {
                continue;
            }
            let opening = chars[k..next].iter().all(|c| c.is_whitespace() || "¿¡«»„“”‘’\"'([{—–-".contains(*c));
            k = next;
            if !opening {
                left -= 1;
                if left == 0 {
                    break;
                }
            }
        }
        if chars[..k].iter().any(|&c| matches!(c as u32, 0x0600..=0x08FF)) {
            while k < end && !chars[k].is_whitespace() {
                k += 1;
            }
        }
        let k = k.min(end);
        if k == 0 {
            return None;
        }
        let st = doc.get_style_at(0);
        let blank = self.shape_blank(doc, font, sf, 0);
        let pitch = blank.get_line_size(0).y + ps.line_spacing;
        // altura de las mayúsculas de ESTA fuente (en proporción al tamaño)
        let mut cap_h = 0.0f32;
        if let Some(rid) = ts.shaped_text_get_glyphs(blank.get_line_rid(0)).iter_shared()
            .find_map(|g| g.get("font_rid").and_then(|v| v.try_to::<Rid>().ok())).filter(|r| r.is_valid()) {
            let glyph = ts.font_get_glyph_index(rid, 64, 'H' as i64, 0);
            if glyph != 0 {
                let pts: Option<PackedVector3Array> = ts.font_get_glyph_contours(rid, 2048, glyph).get("points").and_then(|v| v.try_to().ok());
                cap_h = pts.map_or(0.0, |p| p.as_slice().iter().map(|v| v.y.abs()).fold(0.0, f32::max)) / 2048.0;
            }
        }
        if !(0.3..=1.2).contains(&cap_h) {
            cap_h = 0.75;
        }
        let mut size = (((ps.drop_cap - 1) as f32) * pitch + cap_h * st.font_size) / cap_h;
        let mut tp = self.shape_range(doc, chars, font, sf, 0, k, -1.0, Some(size));
        let mut w = tp.get_line_size(0).x;
        // marco estrecho: la capital no pasa de la mitad del ancho
        if w > wrap_w * 0.5 {
            size = (size * wrap_w * 0.5 / w).max(st.font_size);
            tp = self.shape_range(doc, chars, font, sf, 0, k, -1.0, Some(size));
            w = tp.get_line_size(0).x;
        }
        let gap = if ps.drop_cap_gap > 0.0 { ps.drop_cap_gap } else { st.font_size * 0.3 };
        let mut body = k;
        while body < end && chars[body] == ' ' {
            body += 1;
        }
        Some(DropCap { tp, lines: ps.drop_cap, width: w, gap, body, size, pitch })
    }

    /// ¿El texto empieza de derecha a izquierda? (dirección pedida o, en
    /// automático, la de su primera letra)
    fn starts_rtl(&self, chars: &[char]) -> bool {
        match self.direction {
            1 => false,
            2 => true,
            _ => chars.iter().find(|c| c.is_alphabetic()).is_some_and(|&c|
                matches!(c as u32, 0x0590..=0x08FF | 0xFB1D..=0xFDFF | 0xFE70..=0xFEFF)),
        }
    }

    fn new_block(&self, doc: &TextDocument, width: f32) -> Gd<TextParagraph> {
        let mut tp = TextParagraph::new_gd();
        tp.set_width(width);
        tp.set_alignment(match doc.para_style.align {
            HAlign::Left => HorizontalAlignment::LEFT,
            HAlign::Center => HorizontalAlignment::CENTER,
            HAlign::Right => HorizontalAlignment::RIGHT,
            HAlign::Justify => HorizontalAlignment::FILL,
        });
        // Dirección (derecha a izquierda para árabe / hebreo)
        tp.set_direction(match self.direction {
            1 => godot::classes::text_server::Direction::LTR,
            2 => godot::classes::text_server::Direction::RTL,
            _ => godot::classes::text_server::Direction::AUTO,
        });
        tp
    }

    fn shape_blank(&self, doc: &TextDocument, font: &Gd<Font>, sf: &StyleFonts, at: usize) -> Gd<TextParagraph> {
        let st = doc.get_style_at(at);
        let f = self.run_font(font, sf, &st);
        let mut tp = self.new_block(doc, -1.0);
        tp.add_string_ex(" ", &f, st.font_size.round().max(4.0) as i32).language(self.language.as_str()).done();
        tp
    }

    /// Forma los caracteres [from, to) con el estilo de cada tramo (`size`:
    /// tamaño impuesto a todos, para la letra capital).
    #[allow(clippy::too_many_arguments)]
    fn shape_range(&self, doc: &TextDocument, chars: &[char], font: &Gd<Font>, sf: &StyleFonts,
        from: usize, to: usize, width: f32, size: Option<f32>) -> Gd<TextParagraph> {
        let mut tp = self.new_block(doc, width);
        let mut run_start = 0usize;
        for r in &doc.runs {
            let a = run_start.max(from);
            let b = (run_start + r.length).min(to);
            run_start += r.length;
            if a < b {
                let slice: String = chars[a..b].iter().collect();
                let f = self.run_font(font, sf, &r.style);
                let fs = size.unwrap_or(r.style.font_size).round().max(4.0) as i32;
                tp.add_string_ex(&GString::from(slice.as_str()), &f, fs).language(self.language.as_str()).done();
            }
            if run_start >= to {
                break;
            }
        }
        tp
    }

    /// Fuente de un tramo, con las funciones OpenType del texto.
    fn run_font(&self, font: &Gd<Font>, sf: &StyleFonts, style: &TextStyle) -> Gd<Font> {
        let run_font = Self::resolve_font_variation(font, sf, style);
        if self.features.is_empty() && !self.vertical {
            return run_font;
        }
        let mut fv = FontVariation::new_gd();
        fv.set_base_font(&run_font);
        let mut d = Dictionary::<Variant, Variant>::new();
        for (tag, val) in &self.features {
            d.set(&GString::from(tag.as_str()).to_variant(), &val.to_variant());
        }
        if self.vertical {
            // formas verticales de 、。「」ー…（fuentes CJK que las traen）
            d.set(&GString::from("vert").to_variant(), &1i64.to_variant());
            d.set(&GString::from("vrt2").to_variant(), &1i64.to_variant());
        }
        fv.set_opentype_features(&d);
        fv.upcast()
    }

    /// Coloca los glifos ya formados (horizontalmente) en columnas
    /// verticales: cada letra derecha, de arriba abajo, centrada en su
    /// columna; columnas de derecha a izquierda.
    fn layout_vertical(&mut self, tp: &Gd<TextParagraph>, line_spacing: f32, doc: &TextDocument) {
        let Some(ts) = TextServerManager::singleton().get_primary_interface() else { return };
        let pad_l = if self.is_paragraph { self.frame.padding_left } else { 0.0 };
        let pad_r = if self.is_paragraph { self.frame.padding_right } else { 0.0 };
        let pad_t = if self.is_paragraph { self.frame.padding_top } else { 0.0 };
        let pad_b = if self.is_paragraph { self.frame.padding_bottom } else { 0.0 };
        let avail_h = if self.is_paragraph && self.frame.height > 20.0 && self.frame.height < 50000.0 {
            (self.frame.height - pad_t - pad_b).max(20.0)
        } else {
            f32::MAX
        };
        // 1.ª pasada: columna, y y alto de celda de cada glifo
        struct G { col: usize, y: f32, h: f32, adv: f32, a: f32, d: f32, start: usize, end: usize, punct: bool }
        let mut gs: Vec<G> = Vec::new();
        let mut cols: Vec<(f32, f32, usize)> = Vec::new();   // (ancho, alto usado, 1.er carácter)
        let n = tp.get_line_count();
        for l in 0..n {
            let a = tp.get_line_ascent(l);
            let d = tp.get_line_descent(l);
            let cw = a + d + line_spacing;
            let r = tp.get_line_range(l);
            cols.push((cw, 0.0, r.x.max(0) as usize));
            self.vline_start.push(gs.len());
            for g in ts.shaped_text_get_glyphs(tp.get_line_rid(l)).iter_shared() {
                let adv = g.get("advance").and_then(|v| v.try_to::<f32>().ok()).unwrap_or(0.0);
                let repeat = g.get("repeat").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(1).max(1);
                let start = g.get("start").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(0).max(0) as usize;
                let end = g.get("end").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(start as i64 + 1).max(start as i64) as usize;
                // salto de línea final: sin celda visible
                let ch = doc.text.chars().nth(start).unwrap_or(' ');
                let h = if ch == '\n' || ch == '\r' { 0.0 } else { adv.max(0.0) };
                for _ in 0..repeat {
                    let ci = cols.len() - 1;
                    if h > 0.0 && cols[ci].1 > 0.0 && cols[ci].1 + h > avail_h {
                        cols.push((cw, 0.0, start));   // no cabe: columna nueva
                    }
                    let ci = cols.len() - 1;
                    // 、。，． van arriba a la derecha de su casilla en vertical
                    // (la fuente de respaldo CJK no aplica «vert» desde aquí)
                    let punct = matches!(ch, '、' | '。' | '，' | '．' | '︒' | '︑');
                    gs.push(G { col: ci, y: cols[ci].1, h, adv, a, d, start, end, punct });
                    cols[ci].1 += h;
                }
            }
        }
        let total_w: f32 = cols.iter().map(|c| c.0).sum();
        let max_h: f32 = cols.iter().map(|c| c.1).fold(0.0, f32::max);
        let inner_w = if self.is_paragraph { (self.frame.width - pad_l - pad_r).max(total_w) } else { total_w };
        let col_h = if avail_h < f32::MAX { avail_h } else { max_h };
        // borde izquierdo de cada columna (la 1.ª, a la derecha)
        let mut lefts: Vec<f32> = Vec::with_capacity(cols.len());
        let mut x = pad_l + inner_w;
        for c in &cols {
            x -= c.0;
            lefts.push(x);
        }
        // alineación a lo largo de la columna: izquierda = arriba,
        // centro = centro, derecha = abajo
        let shift = |used: f32| -> f32 {
            match doc.para_style.align {
                HAlign::Center => ((col_h - used) * 0.5).max(0.0),
                HAlign::Right => (col_h - used).max(0.0),
                _ => 0.0,
            }
        };
        for g in &gs {
            let left = lefts[g.col];
            let cw = cols[g.col].0;
            let top = pad_t + shift(cols[g.col].1) + g.y;
            // glifo derecho centrado en la columna; caja de la letra (em)
            // centrada en la celda
            let mut gx = left + (cw - g.adv) * 0.5;
            let mut base = top + g.h * 0.5 + (g.a - g.d) * 0.5;
            if g.punct {
                gx += g.adv * 0.6;
                base -= g.h * 0.6;
            }
            self.vglyph_pos.push(Vector2::new(gx, base));
            if g.h > 0.0 {
                self.vcells.push(VCell { start: g.start, end: g.end, rect: Rect2::new(Vector2::new(left, top), Vector2::new(cw, g.h)) });
            }
        }
        for (i, c) in cols.iter().enumerate() {
            self.vcols.push((c.2, Rect2::new(Vector2::new(lefts[i], pad_t + shift(c.1)), Vector2::new(c.0, c.1.max(1.0)))));
        }
        // los rectángulos de línea pasan a ser los de su columna
        for (l, line) in self.lines.iter_mut().enumerate() {
            if let Some(ci) = gs.get(self.vline_start.get(l).copied().unwrap_or(usize::MAX)).map(|g| g.col) {
                line.rect = self.vcols[ci].1;
            } else if l < self.vcols.len() {
                line.rect = self.vcols[l].1;
            }
        }
        let content_h = if avail_h < f32::MAX { avail_h } else { max_h.max(20.0) };
        self.content_size = Vector2::new(inner_w + pad_l + pad_r, content_h + pad_t + pad_b);
        self.is_overset = self.is_paragraph && self.frame.width > 10.0 && total_w + pad_l + pad_r > self.frame.width + 1.0;
    }

    /// Resuelve negrita/cursiva: primero el archivo REAL del estilo
    /// (StyleFonts: Inter-Bold, Inter-Italic, Inter-BoldItalic…); lo que no
    /// tenga archivo se sintetiza sobre el más cercano. El emboldening
    /// sintético sobre MSDF dejaba muescas blancas en las uniones cóncavas.
    fn resolve_font_variation(base_font: &Gd<Font>, sf: &StyleFonts, style: &TextStyle) -> Gd<Font> {
        let f = Self::resolve_style_font(base_font, sf, style);
        // Interletra POR RUN (efectos "interletra progresiva", formato por
        // letra): antes se guardaba en el run pero el layout la ignoraba.
        let ls = style.letter_spacing.round() as i32;
        if ls == 0 {
            return f;
        }
        let mut var_font = FontVariation::new_gd();
        var_font.set_base_font(&f);
        var_font.set_spacing(godot::classes::text_server::SpacingType::GLYPH, ls);
        var_font.upcast()
    }

    fn resolve_style_font(base_font: &Gd<Font>, sf: &StyleFonts, style: &TextStyle) -> Gd<Font> {
        let (bold, italic) = (style.bold, style.italic);
        // Tramo con otra FAMILIA: su archivo real (peso/cursiva) o la regular
        // de esa familia con negrita/cursiva sintetizadas.
        if !style.font_family.is_empty() {
            let w = sf.effective_weight(style);
            if let Some(f) = sf.families.get(&(style.font_family.clone(), w, italic)) {
                return f.clone();
            }
            if let Some(reg) = sf.families.get(&(style.font_family.clone(), 400, false)) {
                let synth_b = w >= 600;
                if !synth_b && !italic {
                    return reg.clone();
                }
                let mut v = FontVariation::new_gd();
                v.set_base_font(reg);
                if synth_b {
                    v.set_variation_embolden(0.35);
                }
                if italic {
                    v.set_variation_transform(godot::builtin::Transform2D::from_cols(
                        Vector2::new(1.0, 0.0),
                        Vector2::new(0.22, 1.0),
                        Vector2::ZERO,
                    ));
                }
                return v.upcast();
            }
        }
        // Peso por run: archivo REAL de ese peso (Inter-Medium, -Black…).
        let w = sf.effective_weight(style);
        let base_w = if sf.base_weight > 0 { sf.base_weight } else { 400 };
        if w == base_w && !italic {
            return base_font.clone();
        }
        let table = if italic { &sf.italic_w } else { &sf.roman_w };
        if let Some(f) = table.get(&w) {
            return f.clone();
        }
        if !bold && !italic {
            return base_font.clone();
        }
        // (fuente, falta_negrita, falta_cursiva)
        let (src, synth_bold, synth_italic) = match (bold, italic) {
            (true, true) => match (&sf.bold_italic, &sf.bold, &sf.italic) {
                (Some(bi), _, _) => (bi.clone(), false, false),
                (None, Some(b), _) => (b.clone(), false, true),
                (None, None, Some(i)) => (i.clone(), true, false),
                _ => (base_font.clone(), true, true),
            },
            (true, false) => match &sf.bold {
                Some(b) => (b.clone(), false, false),
                None => (base_font.clone(), true, false),
            },
            _ => match &sf.italic {
                Some(i) => (i.clone(), false, false),
                None => (base_font.clone(), false, true),
            },
        };
        if !synth_bold && !synth_italic {
            return src;
        }
        let mut var_font = FontVariation::new_gd();
        var_font.set_base_font(&src);
        if synth_bold {
            var_font.set_variation_embolden(0.35);
        }
        if synth_italic {
            var_font.set_variation_transform(godot::builtin::Transform2D::from_cols(
                Vector2::new(1.0, 0.0),
                Vector2::new(0.22, 1.0),
                Vector2::ZERO,
            ));
        }
        var_font.upcast()
    }

    /// Hit-testing: convierte coordenadas locales de ratón a índice de carácter
    pub fn hit_test(&self, point: Vector2) -> usize {
        if self.vertical {
            return self.v_hit_test(point);
        }
        if self.lines.is_empty() {
            return 0;
        }

        let base_x = if self.is_paragraph { self.frame.padding_left } else { 0.0 };
        let base_y = if self.is_paragraph { self.frame.padding_top + self.vert_offset } else { 0.0 };

        if let Some(tp) = self.paragraphs.first().filter(|_| !self.by_paragraph) {
            let tp_coords = point - Vector2::new(base_x, base_y);
            let hit = tp.hit_test(tp_coords);
            if hit >= 0 {
                return hit as usize;
            }
        }

        if let Some(c) = self.cap.as_ref().filter(|c| c.rect.contains_point(point)) {
            // mitad izquierda = antes de la capital; derecha = después
            return self.hit_in_line(c, point.x);
        }

        let tsm = TextServerManager::singleton();
        let ts = tsm.get_primary_interface();

        let mut best_line = 0;
        let mut min_dist = f32::MAX;

        for (i, line) in self.lines.iter().enumerate() {
            let r = line.rect;
            if r.contains_point(point) {
                best_line = i;
                break;
            }
            let dx = if point.x < r.position.x {
                r.position.x - point.x
            } else if point.x > r.position.x + r.size.x {
                point.x - (r.position.x + r.size.x)
            } else {
                0.0
            };
            let dy = if point.y < r.position.y {
                r.position.y - point.y
            } else if point.y > r.position.y + r.size.y {
                point.y - (r.position.y + r.size.y)
            } else {
                0.0
            };
            let dist = dx * dx + dy * dy;
            if dist < min_dist {
                min_dist = dist;
                best_line = i;
            }
        }

        let line = &self.lines[best_line];
        if let Some(ref ts) = ts {
            let local_x = point.x - line.rect.position.x;
            if self.by_paragraph {
                let hit = ts.shaped_text_hit_test_position(line.line_rid, local_x as f64).max(0) as usize;
                return (line.base + hit).clamp(line.char_start, line.char_end);
            }
            let hit_grapheme = ts.shaped_text_hit_test_grapheme(line.line_rid, local_x as f64);
            if hit_grapheme >= 0 {
                return (hit_grapheme as usize).clamp(line.char_start, line.char_end);
            }
        }

        if point.x <= line.rect.position.x {
            return line.char_start;
        }
        if point.x >= line.rect.position.x + line.rect.size.x {
            return line.char_end;
        }
        let ratio = ((point.x - line.rect.position.x) / line.rect.size.x.max(1.0)).clamp(0.0, 1.0);
        let chars_in_line = line.char_end.saturating_sub(line.char_start);
        let offset = (ratio * chars_in_line as f32).round() as usize;
        line.char_start + offset
    }

    /// Carácter de ESA línea más cercano a `x`.
    pub fn hit_in_line(&self, line: &LineInfo, x: f32) -> usize {
        let Some(ts) = TextServerManager::singleton().get_primary_interface() else { return line.char_start };
        let hit = ts.shaped_text_hit_test_position(line.line_rid, (x - line.rect.position.x) as f64).max(0) as usize;
        (line.base + hit).clamp(line.char_start, line.char_end)
    }

    /// Retorna el rectángulo visual del cursor (caret) para una posición de carácter
    pub fn caret_rect(&self, char_idx: usize) -> Rect2 {
        if self.vertical {
            return self.v_caret_rect(char_idx);
        }
        if self.lines.is_empty() {
            let base_x = if self.is_paragraph { self.frame.padding_left } else { 0.0 };
            let base_y = if self.is_paragraph { self.frame.padding_top } else { 2.0 };
            return Rect2::new(Vector2::new(base_x, base_y), Vector2::new(2.0, 24.0));
        }

        let tsm = TextServerManager::singleton();
        let ts = tsm.get_primary_interface();

        // Justo tras la capital el cursor va en la línea de texto, no en ella.
        let cap = self.cap.iter().filter(|c| char_idx < c.char_end);
        for line in cap.chain(self.lines.iter()) {
            if char_idx >= line.char_start && char_idx <= line.char_end {
                let h = (line.ascent + line.descent).max(line.rect.size.y).max(16.0);
                let y = line.rect.position.y;

                if char_idx == line.char_start {
                    return Rect2::new(Vector2::new(line.rect.position.x, y), Vector2::new(2.0, h));
                }

                if let Some(ref ts) = ts {
                    let sel = ts.shaped_text_get_selection(
                        line.line_rid,
                        (line.char_start - line.base) as i64,
                        (char_idx - line.base) as i64,
                    );
                    if !sel.is_empty() {
                        if let Some(last_span) = sel.as_slice().last() {
                            let x = line.rect.position.x + last_span.y;
                            return Rect2::new(Vector2::new(x, y), Vector2::new(2.0, h));
                        }
                    }
                }

                let ratio = if line.char_end > line.char_start {
                    ((char_idx - line.char_start) as f32) / ((line.char_end - line.char_start) as f32)
                } else {
                    0.0
                };
                let x = line.rect.position.x + (ratio * line.rect.size.x);
                return Rect2::new(Vector2::new(x, y), Vector2::new(2.0, h));
            }
        }

        if let Some(last) = self.lines.last() {
            let x = last.rect.position.x + last.rect.size.x;
            let y = last.rect.position.y;
            let h = (last.ascent + last.descent).max(last.rect.size.y).max(16.0);
            return Rect2::new(Vector2::new(x, y), Vector2::new(2.0, h));
        }

        Rect2::new(Vector2::ZERO, Vector2::new(2.0, 24.0))
    }

    /// Retorna la lista de rectángulos de selección entre start y end
    pub fn selection_rects(&self, start: usize, end: usize) -> Vec<Rect2> {
        let mut rects = Vec::new();
        let s = start.min(end);
        let e = start.max(end);
        if self.vertical {
            for c in &self.vcells {
                if c.start < e && c.end > s {
                    rects.push(c.rect);
                }
            }
            return rects;
        }
        if s == e || self.lines.is_empty() {
            return rects;
        }

        let tsm = TextServerManager::singleton();
        let ts = tsm.get_primary_interface();

        for line in self.cap.iter().chain(self.lines.iter()) {
            if line.char_end <= s || line.char_start >= e {
                continue;
            }
            let overlap_start = line.char_start.max(s);
            let overlap_end = line.char_end.min(e);
            let y = line.rect.position.y;
            let h = (line.ascent + line.descent).max(line.rect.size.y);

            if let Some(ref ts) = ts {
                let sel = ts.shaped_text_get_selection(
                    line.line_rid,
                    (overlap_start - line.base) as i64,
                    (overlap_end - line.base) as i64,
                );
                if !sel.is_empty() {
                    for span in sel.as_slice() {
                        let x = line.rect.position.x + span.x.min(span.y);
                        let w = (span.y - span.x).abs().max(2.0);
                        rects.push(Rect2::new(Vector2::new(x, y), Vector2::new(w, h)));
                    }
                    continue;
                }
            }

            let chars_in_line = (line.char_end - line.char_start).max(1) as f32;
            let x1_ratio = ((overlap_start - line.char_start) as f32) / chars_in_line;
            let x2_ratio = ((overlap_end - line.char_start) as f32) / chars_in_line;

            let x = line.rect.position.x + (x1_ratio * line.rect.size.x);
            let w = ((x2_ratio - x1_ratio) * line.rect.size.x).max(2.0);

            rects.push(Rect2::new(Vector2::new(x, y), Vector2::new(w, h)));
        }

        rects
    }

    /// Vertical: carácter bajo el punto (mitad de arriba de una letra =
    /// antes de ella; mitad de abajo = después).
    fn v_hit_test(&self, p: Vector2) -> usize {
        let mut best: Option<(f32, usize)> = None;
        for c in &self.vcells {
            let r = c.rect;
            let dx = (r.position.x - p.x).max(p.x - (r.position.x + r.size.x)).max(0.0);
            let dy = (r.position.y - p.y).max(p.y - (r.position.y + r.size.y)).max(0.0);
            let d = dx * dx * 4.0 + dy * dy;   // la columna pesa más que la altura
            let idx = if p.y > r.position.y + r.size.y * 0.5 { c.end } else { c.start };
            if best.map_or(true, |(bd, _)| d < bd) {
                best = Some((d, idx));
            }
        }
        // columna vacía (línea en blanco) más cerca que cualquier letra
        for (start, r) in &self.vcols {
            if p.x >= r.position.x && p.x <= r.position.x + r.size.x
                && !self.vcells.iter().any(|c| c.rect.position.x == r.position.x) {
                return *start;
            }
        }
        best.map(|b| b.1).unwrap_or(0)
    }

    /// Vertical: el cursor es una raya HORIZONTAL encima de la letra.
    fn v_caret_rect(&self, idx: usize) -> Rect2 {
        for c in &self.vcells {
            if c.start == idx {
                return Rect2::new(c.rect.position, Vector2::new(c.rect.size.x, 2.0));
            }
        }
        // después de la última letra de su columna
        let mut after: Option<&VCell> = None;
        for c in &self.vcells {
            if c.end == idx {
                after = Some(c);
            }
        }
        // salvo que idx empiece una columna vacía (línea en blanco)
        for (start, r) in &self.vcols {
            if *start == idx && !self.vcells.iter().any(|c| c.start >= idx && c.rect.position.x == r.position.x) {
                if after.map_or(true, |a| a.rect.position.x != r.position.x) {
                    return Rect2::new(r.position, Vector2::new(r.size.x, 2.0));
                }
            }
        }
        if let Some(c) = after {
            return Rect2::new(c.rect.position + Vector2::new(0.0, c.rect.size.y - 2.0), Vector2::new(c.rect.size.x, 2.0));
        }
        Rect2::new(Vector2::ZERO, Vector2::new(24.0, 2.0))
    }

    /// Dibuja el texto en el CanvasItem de Godot (soporta colores, opacidad, desplazamiento de baseline y trazos por letra/run)
    ///
    /// `oversampling` ≈ px de pantalla por unidad local. Una letra que en
    /// pantalla mediría más de `raster_cap` px ya no se rasteriza: se dibuja
    /// con su contorno (ver vector_glyph), recortada a `cull` (rect local
    /// visible). Devuelve true si algún glifo se dibujó en vectorial.
    pub fn draw(
        &self,
        doc: &TextDocument,
        canvas_rid: Rid,
        pos: Vector2,
        oversampling: f32,
        raster_cap: f32,
        cull: Option<Rect2>,
    ) -> bool {
        let mut used_vector = false;
        if doc.runs.is_empty() {
            return used_vector;
        }

        let base_x = if self.is_paragraph { self.frame.padding_left } else { 0.0 };
        let base_y = if self.is_paragraph { self.frame.padding_top + self.vert_offset } else { 0.0 };
        let draw_origin = pos + Vector2::new(base_x, base_y);

        let _ = draw_origin;
        let tsm = TextServerManager::singleton();
        let ts = match tsm.get_primary_interface() {
            Some(ts) => ts,
            None => return used_vector,
        };

        // Estilo por carácter: índice → run (búsqueda en los límites de runs).
        let mut run_ends: Vec<usize> = Vec::with_capacity(doc.runs.len());
        let mut acc = 0usize;
        for r in &doc.runs {
            acc += r.length;
            run_ends.push(acc);
        }
        let style_at = |char_idx: usize| -> &TextStyle {
            let i = run_ends.partition_point(|&end| end <= char_idx).min(doc.runs.len() - 1);
            &doc.runs[i].style
        };

        // Dibujo GLIFO A GLIFO en la posición de línea calculada por el
        // layout (la misma que usan selección, cursor y hit-test):
        //  · antes, con color uniforme se usaba TextParagraph.draw, que
        //    IGNORA el interlineado → el texto se desfasaba de la selección
        //    (y el resaltado de la última línea "sobraba" por abajo);
        //  · con varios colores se recortaba la línea con clip_l/clip_r, que
        //    descarta un glifo entero si su borde pasa el límite por
        //    redondeo → la última letra de una selección coloreada quedaba
        //    con el color de al lado.
        {
            for (l_idx, line) in self.lines.iter().chain(self.markers.iter()).chain(self.cap.iter()).enumerate() {
                let line_rid = line.line_rid;
                let baseline = pos + line.rect.position + Vector2::new(0.0, line.ascent);
                let glyphs = ts.shaped_text_get_glyphs(line_rid);

                // 2 pasadas: contornos (trazo) debajo, relleno encima.
                for pass in 0..2 {
                    let mut x = 0.0f32;
                    let mut vk = self.vline_start.get(l_idx).copied().unwrap_or(0);
                    for g in glyphs.iter_shared() {
                        let advance = g.get("advance").and_then(|v| v.try_to::<f32>().ok()).unwrap_or(0.0);
                        let repeat = g.get("repeat").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(1).max(1);
                        let start = g.get("start").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(0).max(0) as usize;
                        let index = g.get("index").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(0);
                        let font_rid = g.get("font_rid").and_then(|v| v.try_to::<Rid>().ok());
                        let font_size = g.get("font_size").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(16);
                        let offset = g.get("offset").and_then(|v| v.try_to::<Vector2>().ok()).unwrap_or(Vector2::ZERO);
                        let start = if line.marker { line.base } else { start + line.base };
                        let st = style_at(start);
                        for _ in 0..repeat {
                            if let Some(fr) = font_rid {
                                if index != 0 && fr.is_valid() {
                                    let gp = if self.vertical {
                                        pos + self.vglyph_pos.get(vk).copied().unwrap_or(Vector2::ZERO)
                                            + Vector2::new(st.baseline_shift, 0.0) + offset
                                    } else {
                                        baseline + Vector2::new(x, -st.baseline_shift) + offset
                                    };
                                    let screen_px = font_size as f32 * oversampling;
                                    let vector = raster_cap > 0.0 && screen_px > raster_cap;
                                    // Raster: nunca más de raster_cap px por letra.
                                    let os = if raster_cap > 0.0 && oversampling > 0.0 {
                                        oversampling.min(raster_cap / font_size.max(1) as f32)
                                    } else {
                                        oversampling
                                    };
                                    // El TRAZO va siempre en vectorial: el contorno
                                    // rasterizado de la fuente salía con otro grosor
                                    // (≈0,28 × ancho hacia fuera) que el vectorial de
                                    // zoom alto, y al acercar el trazo «engordaba» y
                                    // tapaba los efectos. Así mide lo mismo a todo zoom:
                                    // centrado en el borde, la mitad hacia fuera (como
                                    // el trazo de formas y pinceles).
                                    if pass == 0 && !vector {
                                        if st.stroke_width > 0.001 && st.stroke_color.a > 0.001 {
                                            // Letra entera, SIN recorte a la pantalla y sin
                                            // marcar modo vectorial: con recorte, mover el
                                            // texto (fusión 3D con 24 copias) obligaba a
                                            // redibujar cada copia en cada fotograma.
                                            let mut sc = st.stroke_color;
                                            sc.a *= st.opacity;
                                            draw_glyph(&ts, fr, index, font_size, st.stroke_width,
                                                screen_px, gp, sc, canvas_rid, None);
                                        }
                                    } else if vector {
                                        used_vector = true;
                                        if pass == 0 {
                                            if st.stroke_width > 0.001 && st.stroke_color.a > 0.001 {
                                                let mut sc = st.stroke_color;
                                                sc.a *= st.opacity;
                                                draw_glyph(&ts, fr, index, font_size, st.stroke_width,
                                                    screen_px, gp, sc, canvas_rid, cull);
                                            }
                                        } else {
                                            let mut fc = st.fill_color;
                                            fc.a *= st.opacity;
                                            draw_glyph(&ts, fr, index, font_size, 0.0, screen_px, gp, fc, canvas_rid, cull);
                                        }
                                    } else if pass == 0 {
                                        if st.stroke_width > 0.001 && st.stroke_color.a > 0.001 {
                                            let mut sc = st.stroke_color;
                                            sc.a *= st.opacity;
                                            ts.font_draw_glyph_outline_ex(fr, canvas_rid, font_size, st.stroke_width.round() as i64, gp, index)
                                                .color(sc)
                                                .oversampling(os)
                                                .done();
                                        }
                                    } else {
                                        let mut fc = st.fill_color;
                                        fc.a *= st.opacity;
                                        ts.font_draw_glyph_ex(fr, canvas_rid, font_size, gp, index)
                                            .color(fc)
                                            .oversampling(os)
                                            .done();
                                    }
                                }
                            }
                            x += advance;
                            vk += 1;
                        }
                    }
                }
            }
        }
        used_vector
    }
}

/// Dónde se apoya un tabulador decimal: el separador del primer número, o su
/// final si es entero (o el del texto si no hay número). Coma o punto según el
/// idioma; sin idioma, el último, salvo que solo separe millares («1.234»).
fn decimal_at(t: &[char], lang: &str) -> usize {
    let Some(a) = t.iter().position(|c| c.is_numeric()) else { return t.len() };
    let is_sep = |c: char| matches!(c, '.' | ',' | '٫' | '\'');
    let mut b = a;
    while b < t.len() && (t[b].is_numeric() || (is_sep(t[b]) && t.get(b + 1).is_some_and(|c| c.is_numeric()))) {
        b += 1;
    }
    let num = &t[a..b];
    let lang = lang.split(['-', '_']).next().unwrap_or("");
    let own = match lang {
        "" => None,
        "en" | "zh" | "ja" | "ko" | "hi" | "he" | "th" => Some('.'),
        "ar" => Some('٫'),
        _ => Some(','),
    };
    if let Some(p) = own.and_then(|o| num.iter().rposition(|&c| c == o)) {
        return a + p;
    }
    match num.iter().rposition(|&c| is_sep(c)) {
        Some(p) if own.is_none() || lang == "ar" => {
            let sep = num[p];
            let digits = num.len() - p - 1;
            let others = num.iter().any(|&c| is_sep(c) && c != sep);
            if digits == 3 && !others && num[..p].iter().any(|&c| c != '0') { b } else { a + p }
        }
        _ => b,
    }
}

#[cfg(test)]
mod tab_tests {
    use super::decimal_at;
    use crate::model::{TabKind, TabStop};
    fn at(s: &str, l: &str) -> usize {
        decimal_at(&s.chars().collect::<Vec<_>>(), l)
    }
    #[test]
    fn decimal() {
        assert_eq!(at("12,50 €", ""), 2);
        assert_eq!(at("1.234,50", ""), 5);
        assert_eq!(at("1,234.50", ""), 5);
        assert_eq!(at("1.234", ""), 5);
        assert_eq!(at("0.125", ""), 1);
        assert_eq!(at("1.234", "en"), 1);
        assert_eq!(at("1.234", "es"), 5);
        assert_eq!(at("€ 7", "es"), 3);
        assert_eq!(at("nada", ""), 4);
        assert_eq!(at("3.", ""), 1);
    }
    #[test]
    fn stops() {
        let t = TabStop::parse_list("300:right:.;x;120;-5:left; 200:decimal: ");
        assert_eq!(t.iter().map(|s| s.pos).collect::<Vec<_>>(), [120.0, 200.0, 300.0]);
        assert_eq!((t[2].kind, t[2].leader), (TabKind::Right, Some('.')));
        assert_eq!((t[1].kind, t[1].leader), (TabKind::Decimal, None));
    }
}

/// Contorno de una letra en curvas Bézier (coordenadas locales del texto).
pub struct GlyphOutline {
    pub char_index: usize,
    pub fill: Color,
    pub stroke: Color,
    pub stroke_width: f32,
    /// Subtrazados: (anclas, asas de entrada, asas de salida) relativas, cerrados.
    pub subs: Vec<(Vec<Vector2>, Vec<Vector2>, Vec<Vector2>)>,
}

/// Contornos TrueType/CFF (z = 1 en curva, 0 control cuadrático, 2 cúbico)
/// → subtrazados cúbicos con asas relativas (como Curve2D).
pub fn contours_to_cubics(pts: &[godot::builtin::Vector3], ends: &[i32], scale: f32, origin: Vector2) -> Vec<(Vec<Vector2>, Vec<Vector2>, Vec<Vector2>)> {
    let mut out = Vec::new();
    let mut start = 0usize;
    for &end in ends {
        let end = end as usize;
        if end < start || end >= pts.len() {
            break;
        }
        let c = &pts[start..=end];
        start = end + 1;
        if c.len() < 2 {
            continue;
        }
        let n = c.len();
        let p = |i: usize| {
            let v = c[i % n];
            Vector2::new(v.x, v.y) * scale + origin
        };
        let tag = |i: usize| c[i % n].z.round() as i32;
        let first_on = (0..n).find(|&i| tag(i) == 1);
        let (o, first) = match first_on {
            Some(i) => (p(i), i),
            None => ((p(0) + p(1)) * 0.5, 0),
        };
        let mut anchors = vec![o];
        let mut ins = vec![Vector2::ZERO];
        let mut outs = vec![Vector2::ZERO];
        let cubic_to = |c1: Vector2, c2: Vector2, e: Vector2, anchors: &mut Vec<Vector2>, ins: &mut Vec<Vector2>, outs: &mut Vec<Vector2>| {
            let last = anchors.len() - 1;
            outs[last] = c1 - anchors[last];
            anchors.push(e);
            ins.push(c2 - e);
            outs.push(Vector2::ZERO);
        };
        let mut conic: Option<Vector2> = None;
        let mut cub: Vec<Vector2> = Vec::new();
        let steps = if first_on.is_some() { n } else { n + 1 };
        for k in 1..=steps {
            let i = first + k;
            let closing = k == steps;
            let (pt, t) = if closing { (o, 1) } else { (p(i), tag(i)) };
            let cur = *anchors.last().unwrap();
            match t {
                1 => {
                    if let Some(cp) = conic.take() {
                        // Cuadrática → cúbica.
                        cubic_to(cur + (cp - cur) * (2.0 / 3.0), pt + (cp - pt) * (2.0 / 3.0), pt, &mut anchors, &mut ins, &mut outs);
                    } else if cub.len() >= 2 {
                        cubic_to(cub[0], cub[1], pt, &mut anchors, &mut ins, &mut outs);
                        cub.clear();
                    } else {
                        anchors.push(pt);
                        ins.push(Vector2::ZERO);
                        outs.push(Vector2::ZERO);
                    }
                }
                0 => {
                    if let Some(cp) = conic {
                        let mid = (cp + pt) * 0.5;
                        cubic_to(cur + (cp - cur) * (2.0 / 3.0), mid + (cp - mid) * (2.0 / 3.0), mid, &mut anchors, &mut ins, &mut outs);
                    }
                    conic = Some(pt);
                }
                _ => cub.push(pt),
            }
        }
        // El último punto repite el primero: se funde (cierre limpio).
        let m = anchors.len();
        if m >= 2 && (anchors[m - 1] - anchors[0]).length() < 1e-4 {
            ins[0] = ins[m - 1];
            anchors.pop();
            ins.pop();
            outs.pop();
        }
        if anchors.len() >= 2 {
            out.push((anchors, ins, outs));
        }
    }
    out
}

impl LayoutEngine {
    /// Contorno de cada letra tal como se DIBUJA (mismas líneas, tramos,
    /// colores y desplazamientos de línea base que `draw`). Para «Convertir
    /// a curvas»: el resultado coincide con lo que se ve en pantalla.
    pub fn glyph_outlines(&self, doc: &TextDocument) -> Vec<GlyphOutline> {
        const REF: i64 = 2048;
        let mut out = Vec::new();
        if doc.runs.is_empty() {
            return out;
        }
        let Some(ts) = TextServerManager::singleton().get_primary_interface() else { return out };
        let mut run_ends: Vec<usize> = Vec::with_capacity(doc.runs.len());
        let mut acc = 0usize;
        for r in &doc.runs {
            acc += r.length;
            run_ends.push(acc);
        }
        let style_at = |char_idx: usize| -> &TextStyle {
            let i = run_ends.partition_point(|&end| end <= char_idx).min(doc.runs.len() - 1);
            &doc.runs[i].style
        };
        {
            for (l_idx, line) in self.lines.iter().chain(self.markers.iter()).chain(self.cap.iter()).enumerate() {
                let baseline = line.rect.position + Vector2::new(0.0, line.ascent);
                let mut x = 0.0f32;
                let mut vk = self.vline_start.get(l_idx).copied().unwrap_or(0);
                for g in ts.shaped_text_get_glyphs(line.line_rid).iter_shared() {
                    let advance = g.get("advance").and_then(|v| v.try_to::<f32>().ok()).unwrap_or(0.0);
                    let repeat = g.get("repeat").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(1).max(1);
                    let start = g.get("start").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(0).max(0) as usize;
                    let index = g.get("index").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(0);
                    let font_rid = g.get("font_rid").and_then(|v| v.try_to::<Rid>().ok());
                    let font_size = g.get("font_size").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(16);
                    let offset = g.get("offset").and_then(|v| v.try_to::<Vector2>().ok()).unwrap_or(Vector2::ZERO);
                    let start = if line.marker { line.base } else { start + line.base };
                        let st = style_at(start);
                    for _ in 0..repeat {
                        if let Some(fr) = font_rid {
                            if index != 0 && fr.is_valid() {
                                let gp = if self.vertical {
                                    self.vglyph_pos.get(vk).copied().unwrap_or(Vector2::ZERO)
                                        + Vector2::new(st.baseline_shift, 0.0) + offset
                                } else {
                                    baseline + Vector2::new(x, -st.baseline_shift) + offset
                                };
                                let data = ts.font_get_glyph_contours(fr, REF, index);
                                let pts: Option<PackedVector3Array> = data.get("points").and_then(|v| v.try_to().ok());
                                let ends: Option<PackedInt32Array> = data.get("contours").and_then(|v| v.try_to().ok());
                                if let (Some(pts), Some(ends)) = (pts, ends) {
                                    let subs = contours_to_cubics(pts.as_slice(), ends.as_slice(), font_size as f32 / REF as f32, gp);
                                    if !subs.is_empty() {
                                        let mut fill = st.fill_color;
                                        fill.a *= st.opacity;
                                        let mut stroke = st.stroke_color;
                                        stroke.a *= st.opacity;
                                        out.push(GlyphOutline { char_index: start, fill, stroke, stroke_width: st.stroke_width, subs });
                                    }
                                }
                            }
                        }
                        x += advance;
                        vk += 1;
                    }
                }
            }
        }
        // Las líneas ya llevan el relleno del marco y la alineación vertical.
        out
    }
}
