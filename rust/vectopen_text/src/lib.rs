pub mod editor;
pub mod layout;
pub mod model;
pub mod vector_glyph;

use godot::builtin::{Array, Color, GString, Rect2, Vector2, Vector2i};
use godot::classes::{
    control::{FocusMode, MouseFilter}, Control, DisplayServer, Font, IControl, InputEvent, InputEventKey,
    InputEventMouseButton, InputEventMouseMotion, Time,
};
use godot::global::{Key, MouseButton};
use godot::prelude::*;

use crate::editor::EditorState;
use crate::layout::StyleFonts;
use crate::layout::LayoutEngine;
use crate::model::{
    HAlign, OverflowMode, TextDocument, TextInteractionState, VarDictionary, VerticalAlignment,
};

struct VectopenTextExtension;

#[gdextension]
unsafe impl ExtensionLibrary for VectopenTextExtension {}

#[derive(GodotClass)]
#[class(base=Control)]
pub struct VectorRichText {
    base: Base<Control>,
    doc: TextDocument,
    layout: LayoutEngine,
    editor: EditorState,
    default_font: Option<Gd<Font>>,
    /// set_font() explícito (FontCore): el tema ya no lo pisa en ready/recalculate.
    explicit_font: bool,
    /// Fuentes REALES por estilo: [negrita, cursiva, negrita+cursiva].
    /// Sin ellas se sintetiza (emboldening/cizalla), que con MSDF deja
    /// muescas blancas en las uniones de las letras.
    style_fonts: StyleFonts,
    accent_color: Color,
    selection_color: Color,
    last_click_msec: u64,
    last_click_pos: Vector2,
    click_count: u32,
    /// Sobremuestreo del raster de los glifos (≈ zoom de pantalla). Sin
    /// MSDF, cada letra se rasteriza a tamaño × oversampling: nítida con
    /// zoom. 0 = el del viewport. Lo fija WorldTextLabel al cambiar el zoom.
    oversampling: f32,
    /// Px de pantalla por letra a partir de los que se dibuja con contornos
    /// en vez de raster (0 = siempre raster). Lo fija WorldTextLabel.
    raster_cap: f32,
    /// Rect local con el que se recortaron los glifos vectoriales en el
    /// último draw; si la vista sale de él (paneo) hay que redibujar.
    vector_cull: Option<Rect2>,
}

#[godot_api]
impl IControl for VectorRichText {
    fn init(base: Base<Control>) -> Self {
        Self {
            base,
            doc: TextDocument::new(""),
            layout: LayoutEngine::default(),
            editor: EditorState::default(),
            default_font: None,
            explicit_font: false,
            style_fonts: StyleFonts::default(),
            accent_color: Color::from_rgb(0.0, 0.478, 1.0),
            selection_color: Color::from_rgba(0.0, 0.478, 1.0, 0.3),
            last_click_msec: 0,
            last_click_pos: Vector2::ZERO,
            click_count: 0,
            oversampling: 0.0,
            raster_cap: 0.0,
            vector_cull: None,
        }
    }

    fn ready(&mut self) {
        if !self.explicit_font {
            let tf = self.base().get_theme_font("font");
            self.default_font = tf;
        }
        self.base_mut().set_mouse_filter(MouseFilter::PASS);
        self.base_mut().set_focus_mode(FocusMode::CLICK);
        self.recalculate();
    }

    fn process(&mut self, delta: f64) {
        if let Some(c) = self.vector_cull {
            if !c.encloses(self.visible_local_rect()) {
                self.base_mut().queue_redraw();
            }
        }
        if self.editor.is_editing {
            if self.editor.tick_blink(delta as f32) {
                self.base_mut().queue_redraw();
            }
        }
    }

    fn draw(&mut self) {
        let canvas_rid = self.base().get_canvas_item();

        // 1. Dibujar rectángulos de selección si está en edición
        if self.editor.is_editing && self.editor.has_selection() {
            if let Some((s, e)) = self.editor.selected_range() {
                let rects = self.layout.selection_rects(s, e);
                let sel_col = self.selection_color;
                for r in rects {
                    self.base_mut().draw_rect(r, sel_col);
                }
            }
        }

        // 2. Dibujar el texto completo a través del TextParagraph (soporta estilos y colores por letra)
        let vis = self.visible_local_rect();
        let cull = vis.grow(vis.size.x.max(vis.size.y) * 0.5);
        let used_vector =
            self.layout.draw(&self.doc, canvas_rid, Vector2::ZERO, self.oversampling, self.raster_cap, Some(cull));
        self.vector_cull = used_vector.then_some(cull);

        // 2b. Subrayado / tachado por run (el layout no los dibujaba: el
        // estilo se guardaba pero nunca se veía). Se usan los rectángulos de
        // línea del rango (los mismos de la selección).
        let mut decos: Vec<(Rect2, Color)> = Vec::new();
        let mut pos = 0usize;
        for r in &self.doc.runs {
            let (s, e) = (pos, pos + r.length);
            pos = e;
            if r.length == 0 || !(r.style.underline || r.style.strikethrough) {
                continue;
            }
            let mut col = r.style.fill_color;
            col.a *= r.style.opacity;
            let thick = (r.style.font_size * 0.06).max(1.0);
            for lr in self.layout.selection_rects(s, e) {
                if r.style.underline {
                    let y = lr.position.y + lr.size.y * 0.86;
                    decos.push((Rect2::new(Vector2::new(lr.position.x, y), Vector2::new(lr.size.x, thick)), col));
                }
                if r.style.strikethrough {
                    let y = lr.position.y + lr.size.y * 0.52;
                    decos.push((Rect2::new(Vector2::new(lr.position.x, y), Vector2::new(lr.size.x, thick)), col));
                }
            }
        }
        for (rect, col) in decos {
            self.base_mut().draw_rect(rect, col);
        }

        // 3. Dibujar el cursor parpadeante (caret)
        if self.editor.is_editing && self.editor.caret_visible {
            let caret_r = self.layout.caret_rect(self.editor.caret_index);
            let acc_col = self.accent_color;
            self.base_mut().draw_rect(caret_r, acc_col);
        }

        // 4. Indicador de desbordamiento (overset text) estilo InDesign / Affinity
        if self.layout.is_overset && self.editor.is_editing {
            let p_sz = self.layout.frame_size;
            let square_r = Rect2::new(Vector2::new(p_sz.x - 12.0, p_sz.y - 12.0), Vector2::new(10.0, 10.0));
            self.base_mut().draw_rect(square_r, Color::from_rgb(0.9, 0.1, 0.1));
        }
    }

    fn gui_input(&mut self, event: Gd<InputEvent>) {
        if let Ok(mb) = event.clone().try_cast::<InputEventMouseButton>() {
            if mb.get_button_index() == MouseButton::LEFT {
                if mb.is_pressed() {
                    let click_pos = mb.get_position();
                    let hit_char = self.layout.hit_test(click_pos);
                    let total = self.doc.char_count();

                    let now_msec = Time::singleton().get_ticks_msec();
                    let is_multi = (now_msec.saturating_sub(self.last_click_msec) < 400)
                        && (click_pos.distance_to(self.last_click_pos) < 8.0);
                    if is_multi || mb.is_double_click() {
                        self.click_count = (self.click_count + 1).max(2);
                    } else {
                        self.click_count = 1;
                    }
                    self.last_click_msec = now_msec;
                    self.last_click_pos = click_pos;

                    if !self.editor.is_editing {
                        if self.click_count >= 2 || mb.is_double_click() {
                            self.start_editing_internal();
                        } else {
                            return;
                        }
                    }

                    let shift = mb.is_shift_pressed();

                    match self.click_count {
                        1 => {
                            if shift {
                                self.editor.move_caret(hit_char, true, total);
                            } else {
                                self.editor.move_caret(hit_char, false, total);
                                self.editor.is_mouse_dragging = true;
                            }
                        }
                        2 => {
                            self.editor.select_word_at(hit_char, &self.doc.text);
                        }
                        3 => {
                            self.editor.select_paragraph_at(hit_char, &self.doc.text);
                        }
                        _ => {
                            self.editor.select_all(total);
                        }
                    }
                    self.base_mut().grab_focus();
                    self.notify_selection_changed();
                    self.base_mut().queue_redraw();
                } else {
                    self.editor.is_mouse_dragging = false;
                }
            }
        } else if let Ok(mm) = event.clone().try_cast::<InputEventMouseMotion>() {
            if self.editor.is_editing && self.editor.is_mouse_dragging {
                let hit_char = self.layout.hit_test(mm.get_position());
                let total = self.doc.char_count();
                self.editor.move_caret(hit_char, true, total);
                self.notify_selection_changed();
                self.base_mut().queue_redraw();
            }
        } else if let Ok(key) = event.clone().try_cast::<InputEventKey>() {
            let undo_key = (key.is_ctrl_pressed() || key.is_meta_pressed())
                && (key.get_keycode() == Key::Z || key.get_keycode() == Key::Y);
            // Escape la gestiona la herramienta (sale de la edición): antes se
            // consumía aquí y Esc no salía (text_format_e2e, letter_fx_e2e).
            let esc = key.get_keycode() == Key::ESCAPE;
            if self.editor.is_editing && key.is_pressed() && !undo_key && !esc {
                // Ctrl+Z / Ctrl+Y siguen al historial de Vectopen (el editor
                // no tiene deshacer propio).
                // Consumir la tecla: si no, sigue hasta los atajos globales del
                // lienzo (letras = cambio de herramienta) y cierra la edición.
                self.base_mut().accept_event();
                self.handle_key_input(&key);
            }
        }
    }
}

// Métodos auxiliares internos de Rust
impl VectorRichText {
    pub fn start_editing_internal(&mut self) {
        if !self.editor.is_editing {
            let total = self.doc.char_count();
            let cur = self.editor.caret_index.min(total);
            self.editor.start_editing(cur, total);
            self.base_mut().set_mouse_filter(MouseFilter::STOP);
            if self.base().is_inside_tree() {
                self.base_mut().grab_focus();
            }
            self.base_mut().emit_signal("editing_started", &[]);
            self.notify_selection_changed();
            self.base_mut().queue_redraw();
        }
    }

    pub fn stop_editing_internal(&mut self) {
        if self.editor.is_editing {
            self.editor.stop_editing();
            self.base_mut().set_mouse_filter(MouseFilter::PASS);
            if self.base().is_inside_tree() {
                self.base_mut().release_focus();
            }
            self.base_mut().emit_signal("editing_finished", &[]);
            self.base_mut().queue_redraw();
        }
    }

    pub fn handle_key_input(&mut self, key: &Gd<InputEventKey>) {
        let code = key.get_keycode();
        let shift = key.is_shift_pressed();
        let ctrl = key.is_ctrl_pressed() || key.is_meta_pressed();
        let total = self.doc.char_count();
        let mut modified_text = false;

        match code {
            // ←/→: con Ctrl (Windows) o Alt (Mac) salta palabras; sin Shift y
            // con selección, va a su borde y la quita (como Office).
            Key::LEFT | Key::RIGHT => {
                let fwd = code == Key::RIGHT;
                let word = ctrl || key.is_alt_pressed();
                if !shift && !word && self.editor.collapse_selection(fwd, total) {
                } else if word {
                    self.editor.move_by_word(fwd, shift, &self.doc.text);
                } else {
                    self.editor.move_by_char(if fwd { 1 } else { -1 }, shift, total);
                }
                self.notify_selection_changed();
            }
            // ↑/↓: línea a línea manteniendo la columna; con Ctrl, de párrafo
            // en párrafo. AvPág/RePág: una «página» de líneas.
            Key::UP | Key::DOWN | Key::PAGEUP | Key::PAGEDOWN => {
                let down = code == Key::DOWN || code == Key::PAGEDOWN;
                let chars: Vec<char> = self.doc.text.chars().collect();
                let cur = self.editor.caret_index;
                if ctrl && (code == Key::UP || code == Key::DOWN) {
                    let target = if down {
                        editor::next_paragraph_start(&chars, cur)
                    } else {
                        let ps = editor::paragraph_start(&chars, cur);
                        if ps < cur || ps == 0 { ps } else { editor::paragraph_start(&chars, ps - 1) }
                    };
                    self.editor.move_caret(target, shift, total);
                } else {
                    let step = if code == Key::PAGEUP || code == Key::PAGEDOWN { self.lines_per_page() } else { 1 };
                    let target = self.caret_after_lines(if down { step as i64 } else { -(step as i64) });
                    self.editor.move_caret(target, shift, total);
                }
                self.notify_selection_changed();
            }
            Key::HOME => {
                let target = if ctrl { 0 } else { self.line_start_for_caret() };
                self.editor.move_caret(target, shift, total);
                self.notify_selection_changed();
            }
            Key::END => {
                let target = if ctrl { total } else { self.line_end_for_caret() };
                self.editor.move_caret(target, shift, total);
                self.notify_selection_changed();
            }
            Key::TAB => {
                self.insert_typed_text("\t");
                modified_text = true;
            }
            Key::BACKSPACE => {
                if let Some((s, e)) = self.editor.selected_range() {
                    self.doc.delete_range(s, e);
                    self.editor.set_selection(s, s, self.doc.char_count());
                    modified_text = true;
                } else if self.editor.caret_index > 0 {
                    let pos = self.editor.caret_index - 1;
                    self.doc.delete_range(pos, pos + 1);
                    self.editor.move_caret(pos, false, self.doc.char_count());
                    modified_text = true;
                }
            }
            Key::DELETE => {
                if let Some((s, e)) = self.editor.selected_range() {
                    self.doc.delete_range(s, e);
                    self.editor.set_selection(s, s, self.doc.char_count());
                    modified_text = true;
                } else if self.editor.caret_index < total {
                    let pos = self.editor.caret_index;
                    self.doc.delete_range(pos, pos + 1);
                    modified_text = true;
                }
            }
            Key::ENTER | Key::KP_ENTER => {
                if ctrl {
                    self.stop_editing_internal();
                    return;
                }
                if self.layout.is_paragraph {
                    self.insert_typed_text("\n");
                    modified_text = true;
                } else {
                    self.stop_editing_internal();
                    return;
                }
            }
            Key::ESCAPE => {
                self.stop_editing_internal();
                return;
            }
            // Grosor con teclado (como Figma): Ctrl+Alt+. más grueso,
            // Ctrl+Alt+, más fino — sobre la selección o todo el texto.
            Key::PERIOD | Key::COMMA if ctrl && key.is_alt_pressed() => {
                let delta = if key.get_keycode() == Key::PERIOD { 100 } else { -100 };
                self.step_weight(delta);
                modified_text = true;
            }
            Key::A if ctrl => {
                self.editor.select_all(total);
                self.notify_selection_changed();
            }
            Key::B if ctrl => {
                let (s, e) = self.editor.selected_range().unwrap_or((0, self.doc.char_count()));
                let all_on = self.doc.range_all(s, e, |st| st.bold);
                self.doc.apply_style_range(s, e, |st| {
                    st.bold = !all_on;
                    // Quitar negrita también baja un peso >= 700 puesto con
                    // Ctrl+Alt+. (si no, seguiría viéndose gruesa).
                    if all_on && st.weight >= 700.0 {
                        st.weight = 400.0;
                    }
                });
                modified_text = true;
            }
            Key::I if ctrl => {
                let (s, e) = self.editor.selected_range().unwrap_or((0, self.doc.char_count()));
                let all_on = self.doc.range_all(s, e, |st| st.italic);
                self.doc.apply_style_range(s, e, |st| st.italic = !all_on);
                modified_text = true;
            }
            Key::U if ctrl => {
                let (s, e) = self.editor.selected_range().unwrap_or((0, self.doc.char_count()));
                let all_on = self.doc.range_all(s, e, |st| st.underline);
                self.doc.apply_style_range(s, e, |st| st.underline = !all_on);
                modified_text = true;
            }
            Key::C if ctrl => {
                if let Some((s, e)) = self.editor.selected_range() {
                    let chars: Vec<char> = self.doc.text.chars().collect();
                    let slice: String = chars[s..e].iter().collect();
                    let gstr = GString::from(slice.as_str());
                    let mut ds = DisplayServer::singleton();
                    ds.clipboard_set(&gstr);
                }
            }
            Key::X if ctrl => {
                if let Some((s, e)) = self.editor.selected_range() {
                    let deleted = self.doc.delete_range(s, e);
                    let gstr = GString::from(deleted.as_str());
                    let mut ds = DisplayServer::singleton();
                    ds.clipboard_set(&gstr);
                    self.editor.set_selection(s, s, self.doc.char_count());
                    modified_text = true;
                }
            }
            Key::V if ctrl => {
                let ds = DisplayServer::singleton();
                let clip = ds.clipboard_get().to_string();
                if !clip.is_empty() {
                    self.insert_typed_text(&clip);
                    modified_text = true;
                }
            }
            _ => {
                let u = key.get_unicode();
                if u >= 32 {
                    if let Some(ch) = char::from_u32(u as u32) {
                        self.insert_typed_text(&ch.to_string());
                        modified_text = true;
                    }
                }
            }
        }

        if modified_text {
            self.recalculate();
            let new_txt: GString = self.doc.text.as_str().into();
            self.base_mut().emit_signal("text_changed", &[new_txt.to_variant()]);
        }
        self.base_mut().queue_redraw();
    }

    pub fn insert_typed_text(&mut self, text: &str) {
        if let Some((s, e)) = self.editor.selected_range() {
            self.doc.delete_range(s, e);
            self.editor.caret_index = s;
        }
        let pos = self.editor.caret_index;
        self.doc.insert_text(pos, text);
        let ins_chars = text.chars().count();
        self.editor.move_caret(pos + ins_chars, false, self.doc.char_count());
        self.notify_selection_changed();
    }

    /// Índice del carácter `delta` líneas más abajo (o arriba) en la MISMA
    /// columna visual; en la primera/última línea va al principio/final.
    pub fn caret_after_lines(&self, delta: i64) -> usize {
        let total = self.doc.char_count();
        if self.layout.lines.is_empty() {
            return if delta < 0 { 0 } else { total };
        }
        let cur = self.editor.caret_index;
        let x = self.layout.caret_rect(cur).position.x;
        let li = self.layout.lines.iter().position(|l| cur >= l.char_start && cur <= l.char_end).unwrap_or(0) as i64;
        let target = li + delta;
        if target < 0 {
            return 0;
        }
        if target >= self.layout.lines.len() as i64 {
            return total;
        }
        let l = &self.layout.lines[target as usize];
        if self.layout.cap.is_some() {
            // (por x,y el punto podría caer en la capital y no avanzar)
            return self.layout.hit_in_line(l, x);
        }
        let y = l.rect.position.y + l.rect.size.y * 0.5;
        self.layout.hit_test(Vector2::new(x, y))
    }

    /// Líneas que caben en el marco (mínimo 1), para AvPág/RePág.
    pub fn lines_per_page(&self) -> usize {
        let h = self.layout.lines.first().map(|l| l.rect.size.y).unwrap_or(0.0);
        let frame = self.layout.frame_size.y;
        if h > 0.0 && frame > h {
            ((frame / h).floor() as usize).max(1)
        } else {
            10
        }
    }

    pub fn line_start_for_caret(&self) -> usize {
        // la capital y la primera línea son una sola para Inicio / Fin
        if self.layout.cap.is_some() && self.layout.lines.first().is_some_and(|l| self.editor.caret_index <= l.char_end) {
            return 0;
        }
        for l in &self.layout.lines {
            if self.editor.caret_index >= l.char_start && self.editor.caret_index <= l.char_end {
                return l.char_start;
            }
        }
        0
    }

    pub fn line_end_for_caret(&self) -> usize {
        if let Some(l) = self.layout.lines.first().filter(|l| self.layout.cap.is_some() && self.editor.caret_index <= l.char_end) {
            return l.char_end;
        }
        for l in &self.layout.lines {
            if self.editor.caret_index >= l.char_start && self.editor.caret_index <= l.char_end {
                return l.char_end;
            }
        }
        self.doc.char_count()
    }

    pub fn recalculate(&mut self) {
        // Antes el tema PISABA la fuente de set_font() en cada recálculo: la
        // familia/peso elegidos en FontCore nunca llegaban al editor nativo.
        if !self.explicit_font {
            if let Some(tf) = self.base().get_theme_font("font") {
                self.default_font = Some(tf);
            }
        }
        let old_overset = self.layout.is_overset;
        self.layout.reflow(&self.doc, self.default_font.clone(), &self.style_fonts);

        let min_sz = self.layout.content_size;
        self.base_mut().set_custom_minimum_size(min_sz);
        if !self.layout.is_paragraph {
            self.base_mut().set_size(min_sz);
        }

        if old_overset != self.layout.is_overset {
            let ov = self.layout.is_overset;
            self.base_mut().emit_signal("overset_changed", &[ov.to_variant()]);
        }
    }

    pub fn notify_selection_changed(&mut self) {
        let (s, e) = self.editor.selected_range().unwrap_or((self.editor.caret_index, self.editor.caret_index));
        let caret = self.editor.caret_index as i64;
        let mut base = self.base_mut();
        base.emit_signal("selection_changed", &[(s as i64).to_variant(), (e as i64).to_variant()]);
        base.emit_signal("caret_changed", &[caret.to_variant()]);
    }
}

// Métodos expuestos a la API de Godot
#[godot_api]
impl VectorRichText {
    #[signal]
    fn text_changed(new_text: GString);

    #[signal]
    fn selection_changed(start: i64, end: i64);

    #[signal]
    fn caret_changed(index: i64);

    #[signal]
    fn editing_started();

    #[signal]
    fn editing_finished();

    #[signal]
    fn overset_changed(has_overflow: bool);

    #[func]
    pub fn ping(&self) -> GString {
        "VectopenText GDExtension v0.1.0".into()
    }

    /// Sobremuestreo del raster de glifos (ver campo `oversampling`).
    #[func]
    pub fn set_oversampling(&mut self, value: f32) {
        let v = value.max(0.0);
        if (v - self.oversampling).abs() > 0.0001 {
            self.oversampling = v;
            self.base_mut().queue_redraw();
        }
    }

    #[func]
    pub fn get_oversampling(&self) -> f32 {
        self.oversampling
    }

    /// Tope de raster por letra (px de pantalla); por encima, contornos.
    #[func]
    pub fn set_raster_cap(&mut self, value: f32) {
        let v = value.max(0.0);
        if (v - self.raster_cap).abs() > 0.0001 {
            self.raster_cap = v;
            self.base_mut().queue_redraw();
        }
    }

    #[func]
    pub fn get_raster_cap(&self) -> f32 {
        self.raster_cap
    }

    /// Parte visible del viewport en coordenadas locales de este control.
    fn visible_local_rect(&self) -> Rect2 {
        let inv = self.base().get_global_transform_with_canvas().affine_inverse();
        let vr = self.base().get_viewport_rect();
        let corners = [
            vr.position,
            vr.position + Vector2::new(vr.size.x, 0.0),
            vr.position + Vector2::new(0.0, vr.size.y),
            vr.end(),
        ];
        let mut min = inv * corners[0];
        let mut max = min;
        for c in &corners[1..] {
            let p = inv * *c;
            min = Vector2::new(min.x.min(p.x), min.y.min(p.y));
            max = Vector2::new(max.x.max(p.x), max.y.max(p.y));
        }
        Rect2::new(min, max - min)
    }

    #[func]
    pub fn set_text(&mut self, text: GString) {
        self.doc.set_text(&text.to_string());
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn get_text(&self) -> GString {
        self.doc.text.as_str().into()
    }

    #[func]
    pub fn set_is_paragraph(&mut self, is_para: bool) {
        self.layout.is_paragraph = is_para;
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn get_is_paragraph(&self) -> bool {
        self.layout.is_paragraph
    }

    #[func]
    pub fn set_frame_size(&mut self, size: Vector2) {
        self.layout.set_frame_size(size);
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn get_frame_size(&self) -> Vector2 {
        self.layout.frame_size
    }

    #[func]
    pub fn set_frame_padding(&mut self, left: f32, top: f32, right: f32, bottom: f32) {
        self.layout.frame.padding_left = left.max(0.0);
        self.layout.frame.padding_top = top.max(0.0);
        self.layout.frame.padding_right = right.max(0.0);
        self.layout.frame.padding_bottom = bottom.max(0.0);
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn get_frame_padding(&self) -> Rect2 {
        Rect2::new(
            Vector2::new(self.layout.frame.padding_left, self.layout.frame.padding_top),
            Vector2::new(self.layout.frame.padding_right, self.layout.frame.padding_bottom),
        )
    }

    #[func]
    pub fn set_columns(&mut self, columns: i64, column_gap: f32) {
        self.layout.frame.columns = (columns as u32).max(1);
        self.layout.frame.column_gap = column_gap.max(0.0);
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn get_columns(&self) -> i64 {
        self.layout.frame.columns as i64
    }

    #[func]
    pub fn get_column_gap(&self) -> f32 {
        self.layout.frame.column_gap
    }

    #[func]
    pub fn set_vertical_alignment(&mut self, alignment: GString) {
        self.layout.frame.vertical_alignment = VerticalAlignment::from_str(&alignment.to_string());
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn get_vertical_alignment(&self) -> GString {
        GString::from(self.layout.frame.vertical_alignment.to_str())
    }

    #[func]
    pub fn set_overflow_mode(&mut self, mode: GString) {
        self.layout.frame.overflow_mode = OverflowMode::from_str(&mode.to_string());
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn get_overflow_mode(&self) -> GString {
        GString::from(self.layout.frame.overflow_mode.to_str())
    }

    #[func]
    pub fn get_frame_bounds(&self) -> Vector2 {
        Vector2::new(self.layout.frame.width, self.layout.frame.height)
    }

    #[func]
    pub fn get_content_bounds(&self) -> Vector2 {
        self.layout.content_size
    }

    #[func]
    pub fn get_content_size(&self) -> Vector2 {
        self.layout.content_size
    }

    #[func]
    pub fn is_overset(&self) -> bool {
        self.layout.is_overset
    }

    #[func]
    pub fn is_overflowing(&self) -> bool {
        self.layout.is_overset
    }

    #[func]
    pub fn get_line_count(&self) -> i64 {
        self.layout.lines.len() as i64
    }

    #[func]
    pub fn get_line_rect(&self, line_idx: i64) -> Rect2 {
        if line_idx >= 0 && (line_idx as usize) < self.layout.lines.len() {
            self.layout.lines[line_idx as usize].rect
        } else {
            Rect2::default()
        }
    }

    #[func]
    pub fn start_editing(&mut self) {
        self.start_editing_internal();
    }

    #[func]
    pub fn stop_editing(&mut self) {
        self.stop_editing_internal();
    }

    #[func]
    pub fn commit_editing(&mut self) {
        self.stop_editing_internal();
    }

    #[func]
    pub fn cancel_editing(&mut self) {
        self.stop_editing_internal();
    }

    #[func]
    pub fn is_editing(&self) -> bool {
        self.editor.is_editing
    }

    #[func]
    pub fn get_interaction_state(&self) -> GString {
        let state = if self.editor.is_editing {
            if self.editor.is_mouse_dragging {
                TextInteractionState::Dragging
            } else if self.editor.has_selection() {
                TextInteractionState::Selecting
            } else {
                TextInteractionState::Editing
            }
        } else {
            TextInteractionState::Idle
        };
        GString::from(state.to_str())
    }

    /// «Convertir a curvas»: el contorno de cada letra tal como se ve, en
    /// coordenadas locales de este nodo. Cada elemento: {char_index, char,
    /// fill, stroke_color, stroke_width, subs: [{anchors, ins, outs, closed}]}.
    #[func]
    fn get_glyph_outlines(&self) -> VarArray {
        let chars: Vec<char> = self.doc.text.chars().collect();
        let mut arr = VarArray::new();
        for g in self.layout.glyph_outlines(&self.doc) {
            let mut d = VarDictionary::new();
            d.set("char_index", g.char_index as i64);
            d.set("char", chars.get(g.char_index).map(|c| c.to_string()).unwrap_or_default().as_str());
            d.set("fill", g.fill);
            d.set("stroke_color", g.stroke);
            d.set("stroke_width", g.stroke_width);
            let mut subs = VarArray::new();
            for (a, i, o) in &g.subs {
                let mut sd = VarDictionary::new();
                sd.set("anchors", &PackedVector2Array::from(a.as_slice()));
                sd.set("ins", &PackedVector2Array::from(i.as_slice()));
                sd.set("outs", &PackedVector2Array::from(o.as_slice()));
                sd.set("closed", true);
                subs.push(&sd.to_variant());
            }
            d.set("subs", &subs);
            arr.push(&d.to_variant());
        }
        arr
    }

    #[func]
    pub fn get_caret_index(&self) -> i64 {
        self.editor.caret_index as i64
    }

    #[func]
    pub fn set_caret_index(&mut self, idx: i64) {
        let total = self.doc.char_count();
        self.editor.move_caret(idx.max(0) as usize, false, total);
        self.notify_selection_changed();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn get_selection_range(&self) -> Vector2i {
        if let Some((s, e)) = self.editor.selected_range() {
            Vector2i::new(s as i32, e as i32)
        } else {
            Vector2i::new(self.editor.caret_index as i32, self.editor.caret_index as i32)
        }
    }

    #[func]
    pub fn set_selection_range(&mut self, start: i64, end: i64) {
        let total = self.doc.char_count();
        self.editor.set_selection(start.max(0) as usize, end.max(0) as usize, total);
        self.notify_selection_changed();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn select_all(&mut self) {
        let total = self.doc.char_count();
        self.editor.select_all(total);
        self.notify_selection_changed();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn deselect(&mut self) {
        self.editor.selection_active = false;
        self.editor.selection_anchor = self.editor.caret_index;
        self.notify_selection_changed();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn get_char_count(&self) -> i64 {
        self.doc.char_count() as i64
    }

    #[func]
    pub fn get_selected_text(&self) -> GString {
        if let Some((s, e)) = self.editor.selected_range() {
            let chars: Vec<char> = self.doc.text.chars().collect();
            let slice: String = chars[s..e].iter().collect();
            slice.as_str().into()
        } else {
            "".into()
        }
    }

    #[func]
    pub fn get_selection(&self) -> Vector2i {
        self.get_selection_range()
    }

    #[func]
    pub fn set_selection(&mut self, start: i64, end: i64) {
        self.set_selection_range(start, end);
    }

    #[func]
    pub fn hit_test(&self, point: Vector2) -> i64 {
        self.layout.hit_test(point) as i64
    }

    #[func]
    pub fn select_word_at(&mut self, char_idx: i64) {
        self.editor.select_word_at(char_idx.max(0) as usize, &self.doc.text);
        self.notify_selection_changed();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn select_paragraph_at(&mut self, char_idx: i64) {
        self.editor.select_paragraph_at(char_idx.max(0) as usize, &self.doc.text);
        self.notify_selection_changed();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn move_by_word(&mut self, forward: bool, extend_selection: bool) {
        self.editor.move_by_word(forward, extend_selection, &self.doc.text);
        self.notify_selection_changed();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn insert_text(&mut self, text: GString) {
        self.insert_typed_text(&text.to_string());
        self.recalculate();
        let new_txt: GString = self.doc.text.as_str().into();
        self.base_mut().emit_signal("text_changed", &[new_txt.to_variant()]);
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn delete_range(&mut self, start: i64, end: i64) {
        let total = self.doc.char_count();
        let s = (start.max(0) as usize).min(total);
        let e = (end.max(0) as usize).min(total);
        if s < e {
            self.doc.delete_range(s, e);
            self.editor.set_selection(s, s, self.doc.char_count());
            self.recalculate();
            let new_txt: GString = self.doc.text.as_str().into();
            self.base_mut().emit_signal("text_changed", &[new_txt.to_variant()]);
            self.notify_selection_changed();
            self.base_mut().queue_redraw();
        }
    }

    #[func]
    pub fn replace_range(&mut self, start: i64, end: i64, text: GString) {
        let total = self.doc.char_count();
        let s = (start.max(0) as usize).min(total);
        let e = (end.max(0) as usize).min(total);
        if s <= e {
            self.doc.delete_range(s, e);
            let ins_str = text.to_string();
            self.doc.insert_text(s, &ins_str);
            let new_pos = s + ins_str.chars().count();
            self.editor.set_selection(new_pos, new_pos, self.doc.char_count());
            self.recalculate();
            let new_txt: GString = self.doc.text.as_str().into();
            self.base_mut().emit_signal("text_changed", &[new_txt.to_variant()]);
            self.notify_selection_changed();
            self.base_mut().queue_redraw();
        }
    }

    // ── Formato de selección ───────────────────────────────────────────────────

    #[func]
    pub fn apply_color_to_selection(&mut self, color: Color) {
        let (s, e) = self.editor.selected_range().unwrap_or((0, self.doc.char_count()));
        self.doc.apply_style_range(s, e, |st| st.fill_color = color);
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn apply_font_size_to_selection(&mut self, size: f32) {
        let (s, e) = self.editor.selected_range().unwrap_or((0, self.doc.char_count()));
        let clamped = size.clamp(4.0, 400.0);
        self.doc.apply_style_range(s, e, |st| st.font_size = clamped);
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    /// Registra la fuente real de una familia (peso 100..900, cursiva) para
    /// los tramos que usan esa familia.
    #[func]
    pub fn register_family_font(&mut self, family: GString, weight: i64, italic: bool, font: Gd<Font>) {
        let w = ((weight as f32 / 100.0).round() as i32 * 100).clamp(100, 900);
        self.style_fonts.families.insert((family.to_string(), w, italic), font);
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    /// ¿Ya hay una fuente registrada para esa familia/peso/cursiva?
    #[func]
    pub fn has_family_font(&self, family: GString, weight: i64, italic: bool) -> bool {
        let w = ((weight as f32 / 100.0).round() as i32 * 100).clamp(100, 900);
        self.style_fonts.families.contains_key(&(family.to_string(), w, italic))
    }

    /// Fuente (familia) de la selección. "" = la del texto.
    #[func]
    pub fn apply_family_to_selection(&mut self, family: GString) {
        let (s, e) = self.editor.selected_range().unwrap_or((0, self.doc.char_count()));
        let f = family.to_string();
        self.doc.apply_style_range(s, e, |st| st.font_family = f.clone());
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn apply_bold_to_selection(&mut self, bold: bool) {
        let (s, e) = self.editor.selected_range().unwrap_or((0, self.doc.char_count()));
        self.doc.apply_style_range(s, e, |st| st.bold = bold);
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn apply_italic_to_selection(&mut self, italic: bool) {
        let (s, e) = self.editor.selected_range().unwrap_or((0, self.doc.char_count()));
        self.doc.apply_style_range(s, e, |st| st.italic = italic);
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn apply_underline_to_selection(&mut self, underline: bool) {
        let (s, e) = self.editor.selected_range().unwrap_or((0, self.doc.char_count()));
        self.doc.apply_style_range(s, e, |st| st.underline = underline);
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn apply_stroke_to_selection(&mut self, color: Color, width: f32) {
        let (s, e) = self.editor.selected_range().unwrap_or((0, self.doc.char_count()));
        self.doc.apply_style_range(s, e, |st| {
            st.stroke_color = color;
            st.stroke_width = width.max(0.0);
        });
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn apply_opacity_to_selection(&mut self, opacity: f32) {
        let (s, e) = self.editor.selected_range().unwrap_or((0, self.doc.char_count()));
        self.doc.apply_style_range(s, e, |st| {
            st.opacity = opacity.clamp(0.0, 1.0);
        });
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn apply_strikethrough_to_selection(&mut self, strikethrough: bool) {
        let (s, e) = self.editor.selected_range().unwrap_or((0, self.doc.char_count()));
        self.doc.apply_style_range(s, e, |st| {
            st.strikethrough = strikethrough;
        });
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn apply_baseline_shift_to_selection(&mut self, shift: f32) {
        let (s, e) = self.editor.selected_range().unwrap_or((0, self.doc.char_count()));
        self.doc.apply_style_range(s, e, |st| {
            st.baseline_shift = shift;
        });
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn apply_letter_spacing_to_selection(&mut self, spacing: f32) {
        let (s, e) = self.editor.selected_range().unwrap_or((0, self.doc.char_count()));
        self.doc.apply_style_range(s, e, |st| {
            st.letter_spacing = spacing;
        });
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    // ── Formato de párrafo ─────────────────────────────────────────────────────

    /// Rectángulos (locales) que ocupan los caracteres [start, end): para
    /// marcar palabras (corrector ortográfico).
    #[func]
    pub fn get_range_rects(&self, start: i64, end: i64) -> Array<Rect2> {
        let mut out = Array::new();
        if end <= start || start < 0 {
            return out;
        }
        for r in self.layout.selection_rects(start as usize, end as usize) {
            out.push(r);
        }
        out
    }

    /// Dirección: 0 automática, 1 izquierda → derecha, 2 derecha → izquierda.
    #[func]
    pub fn set_text_direction(&mut self, dir: i64) {
        self.layout.direction = dir.clamp(0, 2) as i32;
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    /// Escritura vertical (japonés, chino, coreano): columnas de derecha a
    /// izquierda, letras de arriba abajo.
    #[func]
    pub fn set_vertical(&mut self, on: bool) {
        if self.layout.vertical == on {
            return;
        }
        self.layout.vertical = on;
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn is_vertical(&self) -> bool {
        self.layout.vertical
    }

    #[func]
    pub fn get_text_direction(&self) -> i64 {
        self.layout.direction as i64
    }

    /// Idioma del texto (BCP-47): da la forma correcta de las letras.
    #[func]
    pub fn set_language(&mut self, lang: GString) {
        self.layout.language = lang.to_string();
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn get_language(&self) -> GString {
        GString::from(self.layout.language.as_str())
    }

    /// Funciones OpenType {etiqueta: valor} (liga, smcp, onum, tnum, frac…).
    #[func]
    pub fn set_opentype_features(&mut self, feats: VarDictionary) {
        let mut v: Vec<(String, i64)> = Vec::new();
        for (k, val) in feats.iter_shared() {
            v.push((k.to_string(), val.try_to::<i64>().unwrap_or(1)));
        }
        self.layout.features = v;
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn set_paragraph_align(&mut self, align: GString) {
        self.doc.para_style.align = HAlign::from_str(&align.to_string());
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn get_paragraph_align(&self) -> GString {
        self.doc.para_style.align.to_str().into()
    }

    #[func]
    pub fn set_paragraph_line_spacing(&mut self, spacing: f32) {
        self.doc.para_style.line_spacing = spacing.clamp(-50.0, 200.0);
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn set_paragraph_indents(&mut self, left: f32, right: f32, first: f32) {
        self.doc.para_style.indent_left = left.clamp(0.0, 500.0);
        self.doc.para_style.indent_right = right.clamp(0.0, 500.0);
        self.doc.para_style.indent_first = first.clamp(-500.0, 500.0);
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    /// Espacio antes y después de cada párrafo (el primero no deja espacio
    /// arriba, ni tampoco el primero de cada columna).
    #[func]
    pub fn set_paragraph_spacing(&mut self, before: f32, after: f32) {
        self.doc.para_style.space_before = before.clamp(0.0, 1000.0);
        self.doc.para_style.space_after = after.clamp(0.0, 1000.0);
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    /// Lista: tipo de marca ("" o "none" = sin lista), primer número, hueco de
    /// la marca (0 = automático) y si el primer párrafo es la continuación de
    /// otro marco enlazado (sin marca).
    #[func]
    pub fn set_list(&mut self, kind: GString, start: i64, indent: f32, continues: bool) {
        let ps = &mut self.doc.para_style;
        let kind = kind.to_string();
        let indent = indent.clamp(0.0, 1000.0);
        if ps.list_kind == kind && ps.list_start == start && ps.list_indent == indent && ps.list_continues == continues {
            return;
        }
        ps.list_kind = kind;
        ps.list_start = start;
        ps.list_indent = indent;
        ps.list_continues = continues;
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    /// Hueco de las marcas de lista: a la izquierda (x) o a la derecha (y).
    #[func]
    pub fn get_list_margins(&self) -> Vector2 {
        let w = self.layout.list_width;
        if self.layout.list_rtl { Vector2::new(0.0, w) } else { Vector2::new(w, 0.0) }
    }

    /// Marcos enlazados: cuántos caracteres de `text` (con sus tramos `runs`)
    /// caben en ESTE marco, con su tamaño, columnas, sangrías y lista. No
    /// cambia lo que se ve.
    #[func]
    pub fn fit_count(&mut self, text: GString, runs: Array<VarDictionary>) -> i64 {
        let saved = self.doc.clone();
        self.doc.set_text(&text.to_string());
        if !runs.is_empty() {
            self.doc.from_meta_runs(&runs);
        }
        self.layout.reflow(&self.doc, self.default_font.clone(), &self.style_fonts);
        let n = self.layout.first_overflow().unwrap_or_else(|| self.doc.char_count());
        self.doc = saved;
        self.layout.reflow(&self.doc, self.default_font.clone(), &self.style_fonts);
        n as i64
    }

    /// Líneas tal como se ven, para exportar: {start, end, x, y (línea base),
    /// w, ascent, descent} y, en las marcas de lista, además {marker: texto}.
    #[func]
    pub fn get_line_data(&self) -> VarArray {
        let mut arr = VarArray::new();
        let marks = self.layout.markers.iter().zip(self.layout.marker_texts.iter().map(Some));
        for (l, m) in self.layout.lines.iter().map(|l| (l, None)).chain(marks) {
            let mut d = VarDictionary::new();
            d.set("start", l.char_start as i64);
            d.set("end", l.char_end as i64);
            d.set("x", l.rect.position.x);
            d.set("y", l.rect.position.y + l.ascent);
            d.set("w", l.rect.size.x);
            d.set("ascent", l.ascent);
            d.set("descent", l.descent);
            if let Some(m) = m {
                d.set("marker", m.as_str());
                if l.char_end > l.char_start {
                    d.set("leader", true);
                }
            } else {
                // con tabuladores: cada trozo con su sitio [inicio, fin, x, ancho]
                let parts = self.layout.tab_parts(l);
                if !parts.is_empty() {
                    let mut segs = VarArray::new();
                    for (a, b, x, w) in parts {
                        segs.push(&varray![a as i64, b as i64, x, w].to_variant());
                    }
                    d.set("segs", &segs);
                }
            }
            arr.push(&d.to_variant());
        }
        if let Some(c) = &self.layout.cap {
            // la primera, y con su tamaño de letra en «cap»
            let mut d = VarDictionary::new();
            d.set("start", 0i64);
            d.set("end", c.char_end as i64);
            d.set("x", c.rect.position.x);
            d.set("y", c.rect.position.y + c.ascent);
            d.set("w", c.rect.size.x);
            d.set("ascent", c.ascent);
            d.set("descent", c.descent);
            d.set("cap", self.layout.cap_size);
            arr.insert(0, &d.to_variant());
        }
        arr
    }

    /// Letra capital: líneas que ocupa (menos de 2 = quitarla), número de
    /// letras y separación con el texto (0 = automática).
    #[func]
    pub fn set_drop_cap(&mut self, lines: i64, letters: i64, gap: f32) {
        let ps = &mut self.doc.para_style;
        let v = (lines.clamp(0, 20) as usize, letters.clamp(1, 50) as usize, gap.clamp(0.0, 500.0));
        if (ps.drop_cap, ps.drop_cap_chars, ps.drop_cap_gap) == v {
            return;
        }
        (ps.drop_cap, ps.drop_cap_chars, ps.drop_cap_gap) = v;
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    /// Tabuladores: «posición:tipo:relleno;…» (ver TabStop::parse_list).
    #[func]
    pub fn set_tab_stops(&mut self, stops: GString) {
        let tabs = crate::model::TabStop::parse_list(&stops.to_string());
        if self.doc.para_style.tabs == tabs {
            return;
        }
        self.doc.para_style.tabs = tabs;
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    // ── Metadatos de runs compatibles con Vectopen ─────────────────────────────

    #[func]
    pub fn get_runs_meta(&self) -> Array<VarDictionary> {
        self.doc.to_meta_runs()
    }

    #[func]
    pub fn set_runs_meta(&mut self, runs: Variant) {
        if let Ok(arr) = runs.try_to::<Array<VarDictionary>>() {
            self.doc.from_meta_runs(&arr);
        } else if let Ok(arr) = runs.try_to::<Array<Variant>>() {
            let mut dict_arr = Array::<VarDictionary>::new();
            for v in arr.iter_shared() {
                if let Ok(d) = v.try_to::<VarDictionary>() {
                    dict_arr.push(&d);
                }
            }
            self.doc.from_meta_runs(&dict_arr);
        }
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn set_text_color(&mut self, color: Color) {
        self.apply_color_to_selection(color);
    }

    #[func]
    pub fn get_text_color(&self) -> Color {
        self.doc.runs.first().map(|r| r.style.fill_color).unwrap_or(Color::from_rgb(0.0, 0.0, 0.0))
    }

    #[func]
    pub fn set_stroke_color(&mut self, color: Color) {
        let sw = self.doc.runs.first().map(|r| r.style.stroke_width).unwrap_or(0.0);
        self.apply_stroke_to_selection(color, sw);
    }

    #[func]
    pub fn get_stroke_color(&self) -> Color {
        self.doc.runs.first().map(|r| r.style.stroke_color).unwrap_or(Color::from_rgb(0.0, 0.0, 0.0))
    }

    #[func]
    pub fn set_stroke_width(&mut self, width: f32) {
        let sc = self.doc.runs.first().map(|r| r.style.stroke_color).unwrap_or(Color::from_rgb(0.0, 0.0, 0.0));
        self.apply_stroke_to_selection(sc, width);
    }

    #[func]
    pub fn get_stroke_width(&self) -> f32 {
        self.doc.runs.first().map(|r| r.style.stroke_width).unwrap_or(0.0)
    }

    #[func]
    pub fn set_font(&mut self, font: Gd<Font>) {
        self.default_font = Some(font);
        self.explicit_font = true;
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    /// Fuentes reales por peso: `roman`/`italic` = {peso:int → Font}.
    #[func]
    pub fn set_weight_fonts(&mut self, roman: VarDictionary, italic: VarDictionary, base_weight: i64) {
        let conv = |d: &VarDictionary| {
            let mut m = std::collections::HashMap::new();
            for (k, v) in d.iter_shared() {
                if let (Ok(w), Ok(f)) = (k.try_to::<i64>(), v.try_to::<Gd<Font>>()) {
                    m.insert(w as i32, f);
                }
            }
            m
        };
        self.style_fonts.roman_w = conv(&roman);
        self.style_fonts.italic_w = conv(&italic);
        self.style_fonts.base_weight = base_weight as i32;
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    /// Sube/baja el grosor (±100) de la selección (o de todo el texto).
    #[func]
    pub fn apply_weight_step_to_selection(&mut self, delta: i64) {
        self.step_weight(delta as i32);
        self.recalculate();
        let new_txt: GString = self.doc.text.as_str().into();
        self.base_mut().emit_signal("text_changed", &[new_txt.to_variant()]);
        self.base_mut().queue_redraw();
    }

    /// Fuentes reales para runs en negrita, cursiva y negrita+cursiva
    /// (p.ej. Inter-Bold / Inter-Italic / Inter-BoldItalic de FontCore).
    fn step_weight(&mut self, delta: i32) {
        let total = self.doc.char_count();
        let (s, e) = self.editor.selected_range().unwrap_or((0, total));
        // Peso de partida: el del primer carácter del rango.
        let mut pos = 0usize;
        let mut cur = 400;
        for r in &self.doc.runs {
            if s < pos + r.length || pos + r.length == total {
                cur = self.style_fonts.effective_weight(&r.style);
                break;
            }
            pos += r.length;
        }
        let new_w = (cur + delta).clamp(100, 900);
        self.doc.apply_style_range(s, e, |st| {
            st.weight = new_w as f32;
            st.bold = new_w >= 700;
        });
    }

    #[func]
    pub fn set_style_fonts(&mut self, bold: Option<Gd<Font>>, italic: Option<Gd<Font>>, bold_italic: Option<Gd<Font>>) {
        self.style_fonts.bold = bold;
        self.style_fonts.italic = italic;
        self.style_fonts.bold_italic = bold_italic;
        self.recalculate();
        self.base_mut().queue_redraw();
    }

    #[func]
    pub fn set_font_size(&mut self, size: f32) {
        self.apply_font_size_to_selection(size);
    }

    #[func]
    pub fn get_font_size(&self) -> f32 {
        self.doc.runs.first().map(|r| r.style.font_size).unwrap_or(24.0)
    }
}
