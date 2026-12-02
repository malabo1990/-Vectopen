use godot::builtin::{Rect2, Rid, Vector2};
use godot::global::HorizontalAlignment;
use godot::classes::{Font, FontVariation, TextParagraph, TextServerManager};
use godot::prelude::*;

use crate::vector_glyph::draw_glyph;
use crate::model::{
    ContentBounds, FrameBounds, HAlign, TextDocument, TextFrame, TextStyle, VerticalAlignment,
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
}

pub struct LayoutEngine {
    pub is_paragraph: bool,
    pub frame: TextFrame,
    pub frame_size: Vector2,
    pub content_size: Vector2,
    pub vert_offset: f32,
    pub lines: Vec<LineInfo>,
    pub paragraphs: Vec<Gd<TextParagraph>>,
    pub is_overset: bool,
    /// Dirección del texto: 0 automática (según la escritura), 1 izquierda →
    /// derecha, 2 derecha → izquierda (árabe, hebreo).
    pub direction: i32,
    /// Idioma (BCP-47: "es", "ar", "hi", "ja"…): forma de las letras.
    pub language: String,
    /// Funciones OpenType: [(etiqueta, valor)] — liga, smcp, onum, tnum…
    pub features: Vec<(String, i64)>,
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
            paragraphs: Vec::new(),
            is_overset: false,
            direction: 0,
            language: String::new(),
            features: Vec::new(),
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
        self.paragraphs.clear();
        self.vert_offset = 0.0;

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

        let mut tp = TextParagraph::new_gd();

        // Configurar ancho de envoltura para párrafos considerando columnas y paddings
        let wrap_w = if self.is_paragraph && self.frame.width > 20.0 {
            let col_w = self.frame.column_width();
            let left_ind = doc.para_style.indent_left.max(0.0);
            let right_ind = doc.para_style.indent_right.max(0.0);
            (col_w - left_ind - right_ind).max(20.0)
        } else {
            -1.0
        };
        tp.set_width(wrap_w);

        // Alineación
        let halign = match doc.para_style.align {
            HAlign::Left => HorizontalAlignment::LEFT,
            HAlign::Center => HorizontalAlignment::CENTER,
            HAlign::Right => HorizontalAlignment::RIGHT,
            HAlign::Justify => HorizontalAlignment::FILL,
        };
        tp.set_alignment(halign);
        // Dirección (derecha a izquierda para árabe / hebreo)
        tp.set_direction(match self.direction {
            1 => godot::classes::text_server::Direction::LTR,
            2 => godot::classes::text_server::Direction::RTL,
            _ => godot::classes::text_server::Direction::AUTO,
        });

        // Interlineado
        let line_spacing = doc.para_style.line_spacing;

        // Agregar cada run de texto formateado al TextParagraph
        let mut char_offset = 0;
        let doc_chars: Vec<char> = doc.text.chars().collect();

        for r in &doc.runs {
            if char_offset >= doc_chars.len() {
                break;
            }
            let take = r.length.min(doc_chars.len() - char_offset);
            if take == 0 {
                continue;
            }
            let slice: String = doc_chars[char_offset..char_offset + take].iter().collect();
            let mut run_font = Self::resolve_font_variation(&font, style_fonts, &r.style);
            if !self.features.is_empty() {
                // funciones OpenType sobre la fuente del run
                let mut fv = FontVariation::new_gd();
                fv.set_base_font(&run_font);
                let mut d = Dictionary::<Variant, Variant>::new();
                for (tag, val) in &self.features {
                    d.set(&GString::from(tag.as_str()).to_variant(), &val.to_variant());
                }
                fv.set_opentype_features(&d);
                run_font = fv.upcast();
            }
            let fs = r.style.font_size.round().max(4.0) as i32;

            let gslice = GString::from(slice.as_str());
            tp.add_string_ex(
                &gslice,
                &run_font,
                fs,
            ).language(self.language.as_str()).done();

            char_offset += take;
        }

        let total_lines = tp.get_line_count();

        // 1. Calcular altura acumulada y ancho máximo de las líneas
        let mut unaligned_total_h = 0.0;
        let mut max_line_w: f32 = 0.0;
        for l in 0..total_lines {
            let l_size = tp.get_line_size(l);
            max_line_w = max_line_w.max(l_size.x);
            unaligned_total_h += l_size.y + line_spacing;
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

        for l in 0..total_lines {
            let l_size = tp.get_line_size(l);
            let ascent = tp.get_line_ascent(l);
            let descent = tp.get_line_descent(l);
            let h = l_size.y + line_spacing;

            // En modo párrafo multi-columna, avanzar de columna cuando se supera la altura disponible
            if self.is_paragraph && num_cols > 1 && col_avail_h > 20.0 {
                if (cur_y + h - base_y) > col_avail_h {
                    if col_idx + 1 < num_cols {
                        col_idx += 1;
                        cur_y = base_y;
                    } else {
                        has_column_overflow = true;
                    }
                }
            }

            let col_x = base_x + (col_idx as f32) * (col_w + col_gap);

            let line_range = tp.get_line_range(l);
            let l_start = line_range.x as usize;
            let l_end = line_range.y as usize;

            let align_x = match doc.para_style.align {
                HAlign::Center => ((col_w.max(l_size.x) - l_size.x) * 0.5).max(0.0),
                HAlign::Right => (col_w.max(l_size.x) - l_size.x).max(0.0),
                _ => doc.para_style.indent_left.max(0.0),
            };
            let line_x = col_x + align_x;

            let line_rid = tp.get_line_rid(l);
            self.lines.push(LineInfo {
                char_start: l_start,
                char_end: l_end,
                rect: Rect2::new(Vector2::new(line_x, cur_y), Vector2::new(l_size.x, h)),
                ascent,
                descent,
                line_rid,
            });

            cur_y += h;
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

        self.paragraphs.push(tp);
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
        if self.lines.is_empty() {
            return 0;
        }

        let base_x = if self.is_paragraph { self.frame.padding_left } else { 0.0 };
        let base_y = if self.is_paragraph { self.frame.padding_top + self.vert_offset } else { 0.0 };

        if let Some(tp) = self.paragraphs.first() {
            let tp_coords = point - Vector2::new(base_x, base_y);
            let hit = tp.hit_test(tp_coords);
            if hit >= 0 {
                return hit as usize;
            }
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

    /// Retorna el rectángulo visual del cursor (caret) para una posición de carácter
    pub fn caret_rect(&self, char_idx: usize) -> Rect2 {
        if self.lines.is_empty() {
            let base_x = if self.is_paragraph { self.frame.padding_left } else { 0.0 };
            let base_y = if self.is_paragraph { self.frame.padding_top } else { 2.0 };
            return Rect2::new(Vector2::new(base_x, base_y), Vector2::new(2.0, 24.0));
        }

        let tsm = TextServerManager::singleton();
        let ts = tsm.get_primary_interface();

        for line in &self.lines {
            if char_idx >= line.char_start && char_idx <= line.char_end {
                let h = (line.ascent + line.descent).max(line.rect.size.y).max(16.0);
                let y = line.rect.position.y;

                if char_idx == line.char_start {
                    return Rect2::new(Vector2::new(line.rect.position.x, y), Vector2::new(2.0, h));
                }

                if let Some(ref ts) = ts {
                    let sel = ts.shaped_text_get_selection(
                        line.line_rid,
                        line.char_start as i64,
                        char_idx as i64,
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
        if s == e || self.lines.is_empty() {
            return rects;
        }

        let tsm = TextServerManager::singleton();
        let ts = tsm.get_primary_interface();

        for line in &self.lines {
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
                    overlap_start as i64,
                    overlap_end as i64,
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
        for tp in &self.paragraphs {
            let line_count = tp.get_line_count();
            for l in 0..line_count {
                let l_idx = l as usize;
                if l_idx >= self.lines.len() {
                    break;
                }
                let line = &self.lines[l_idx];
                let line_rid = tp.get_line_rid(l);
                let baseline = pos + line.rect.position + Vector2::new(0.0, line.ascent);
                let glyphs = ts.shaped_text_get_glyphs(line_rid);

                // 2 pasadas: contornos (trazo) debajo, relleno encima.
                for pass in 0..2 {
                    let mut x = 0.0f32;
                    for g in glyphs.iter_shared() {
                        let advance = g.get("advance").and_then(|v| v.try_to::<f32>().ok()).unwrap_or(0.0);
                        let repeat = g.get("repeat").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(1).max(1);
                        let start = g.get("start").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(0).max(0) as usize;
                        let index = g.get("index").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(0);
                        let font_rid = g.get("font_rid").and_then(|v| v.try_to::<Rid>().ok());
                        let font_size = g.get("font_size").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(16);
                        let offset = g.get("offset").and_then(|v| v.try_to::<Vector2>().ok()).unwrap_or(Vector2::ZERO);
                        let st = style_at(start);
                        for _ in 0..repeat {
                            if let Some(fr) = font_rid {
                                if index != 0 && fr.is_valid() {
                                    let gp = baseline + Vector2::new(x, -st.baseline_shift) + offset;
                                    let screen_px = font_size as f32 * oversampling;
                                    let vector = raster_cap > 0.0 && screen_px > raster_cap;
                                    // Raster: nunca más de raster_cap px por letra.
                                    let os = if raster_cap > 0.0 && oversampling > 0.0 {
                                        oversampling.min(raster_cap / font_size.max(1) as f32)
                                    } else {
                                        oversampling
                                    };
                                    if vector {
                                        used_vector = true;
                                        if pass == 0 {
                                            if st.stroke_width > 0.001 && st.stroke_color.a > 0.001 {
                                                let mut sc = st.stroke_color;
                                                sc.a *= st.opacity;
                                                draw_glyph(&ts, fr, index, font_size, st.stroke_width.round(),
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
                        }
                    }
                }
            }
        }
        used_vector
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
        for tp in &self.paragraphs {
            for l in 0..tp.get_line_count() {
                let l_idx = l as usize;
                if l_idx >= self.lines.len() {
                    break;
                }
                let line = &self.lines[l_idx];
                let baseline = line.rect.position + Vector2::new(0.0, line.ascent);
                let mut x = 0.0f32;
                for g in ts.shaped_text_get_glyphs(tp.get_line_rid(l)).iter_shared() {
                    let advance = g.get("advance").and_then(|v| v.try_to::<f32>().ok()).unwrap_or(0.0);
                    let repeat = g.get("repeat").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(1).max(1);
                    let start = g.get("start").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(0).max(0) as usize;
                    let index = g.get("index").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(0);
                    let font_rid = g.get("font_rid").and_then(|v| v.try_to::<Rid>().ok());
                    let font_size = g.get("font_size").and_then(|v| v.try_to::<i64>().ok()).unwrap_or(16);
                    let offset = g.get("offset").and_then(|v| v.try_to::<Vector2>().ok()).unwrap_or(Vector2::ZERO);
                    let st = style_at(start);
                    for _ in 0..repeat {
                        if let Some(fr) = font_rid {
                            if index != 0 && fr.is_valid() {
                                let gp = baseline + Vector2::new(x, -st.baseline_shift) + offset;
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
                    }
                }
            }
        }
        // En párrafos el dibujo se desplaza por el relleno del marco.
        if self.is_paragraph {
            let d = Vector2::new(self.frame.padding_left, self.frame.padding_top + self.vert_offset);
            for g in &mut out {
                for (a, _, _) in &mut g.subs {
                    for p in a.iter_mut() {
                        *p += d;
                    }
                }
            }
        }
        out
    }
}
