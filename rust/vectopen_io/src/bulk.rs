//! LOTES nativos (bulk_tile.gd): bloques de figuras sencillas → JSON del
//! serializador + malla (vértices, colores, índices) + cajas, en todos los
//! núcleos (rayon). Sustituye al camino figura a figura de GDScript:
//!   · `import_svg`: SVG → segmentos en orden: bloques ya hechos o elementos
//!     normales (formato de svg_import.gd) para crear como nodos;
//!   · `build_from_json`: la malla de bloques a partir de su JSON (abrir .vtp,
//!     más detalle al acercar el zoom).
//! Mismas reglas que bulk_geom.gd: contorno según el tamaño en pantalla
//! (`lod` = píxeles por unidad), relleno par-impar, trazo con uniones a
//! inglete / redondas / bisel y extremos planos.

use crate::model::{Item, PathItem, V2};
use lyon_tessellation::math::point;
use lyon_tessellation::path::Path;
use lyon_tessellation::{
    BuffersBuilder, FillOptions, FillRule, FillTessellator, FillVertex, LineCap, LineJoin, StrokeOptions,
    StrokeTessellator, StrokeVertex, VertexBuffers,
};
use rayon::prelude::*;
use serde_json::Value;
use std::collections::HashMap;
use std::fmt::Write as _;

/// Lado de contorno en pantalla al elegir puntos de curvas y elipses (px).
const SEG_PX: f32 = 2.5;

/// Un bloque terminado.
#[derive(Default)]
pub struct Tile {
    /// Figuras en JSON, separadas por comas, sin corchetes (como en el archivo).
    pub json: String,
    pub count: usize,
    /// ¿Algo cuyo detalle depende del zoom? (curvas, elipses)
    pub curves: bool,
    pub verts: Vec<V2>,
    pub cols: Vec<[f32; 4]>,
    pub idx: Vec<u32>,
    /// x0, y0, x1, y1 por figura.
    pub boxes: Vec<f32>,
    /// x0, y0, x1, y1 de todo el bloque.
    pub rect: [f32; 4],
}

pub enum Segment {
    Bulk(Vec<Tile>),
    Items(Vec<Item>),
}

/// Figura lista para teselar (espacio local + transformación).
#[derive(Clone, Default)]
pub struct Shape {
    pub pts: Vec<V2>,
    pub ins: Vec<V2>,
    pub outs: Vec<V2>,
    pub closed: bool,
    /// true = `pts` ya es un contorno de puntos (sin tiradores).
    pub ring: bool,
    pub fill: [f32; 4],
    pub stroke: [f32; 4],
    pub width: f32,
    pub join: i64,
    pub miter: f32,
    /// a, b, c, d, e, f (como model::Xf / Transform2D).
    pub xf: [f32; 6],
    /// elipse: semiejes (los puntos se generan según el lod)
    pub ellipse: Option<V2>,
}

const ID: [f32; 6] = [1.0, 0.0, 0.0, 1.0, 0.0, 0.0];

fn apply(m: &[f32; 6], p: V2) -> V2 {
    [m[0] * p[0] + m[2] * p[1] + m[4], m[1] * p[0] + m[3] * p[1] + m[5]]
}

// ── contorno ────────────────────────────────────────────────────────────────
/// Puntos del contorno: tramos rectos tal cual; curvas con tantos puntos como
/// pida su longitud en pantalla.
fn flatten(s: &Shape, lod: f32) -> Vec<V2> {
    if let Some(h) = s.ellipse {
        let r_px = h[0].max(h[1]) * lod;
        let n = ((std::f32::consts::TAU * r_px / SEG_PX).ceil() as usize).clamp(12, 128);
        return (0..n)
            .map(|i| {
                let a = std::f32::consts::TAU * i as f32 / n as f32;
                [a.cos() * h[0], a.sin() * h[1]]
            })
            .collect();
    }
    if s.ring || s.pts.is_empty() {
        return s.pts.clone();
    }
    let n = s.pts.len();
    let mut out = Vec::with_capacity(n * 4);
    out.push(s.pts[0]);
    let segs = if s.closed { n } else { n - 1 };
    for i in 0..segs {
        let j = (i + 1) % n;
        let a = s.pts[i];
        let b = s.pts[j];
        let o = s.outs.get(i).copied().unwrap_or([0.0, 0.0]);
        let inn = s.ins.get(j).copied().unwrap_or([0.0, 0.0]);
        let c1 = [a[0] + o[0], a[1] + o[1]];
        let c2 = [b[0] + inn[0], b[1] + inn[1]];
        let straight = o[0].abs() < 1e-9 && o[1].abs() < 1e-9 && inn[0].abs() < 1e-9 && inn[1].abs() < 1e-9;
        if straight {
            if !(s.closed && j == 0) {
                out.push(b);
            }
            continue;
        }
        let d = |p: V2, q: V2| ((p[0] - q[0]).powi(2) + (p[1] - q[1]).powi(2)).sqrt();
        let len = (d(a, c1) + d(c1, c2) + d(c2, b) + d(a, b)) * 0.5;
        let steps = ((len * lod / SEG_PX).ceil() as usize).clamp(2, 64);
        for k in 1..=steps {
            if s.closed && j == 0 && k == steps {
                break;
            }
            let t = k as f32 / steps as f32;
            let u = 1.0 - t;
            let (w0, w1, w2, w3) = (u * u * u, 3.0 * u * u * t, 3.0 * u * t * t, t * t * t);
            out.push([
                a[0] * w0 + c1[0] * w1 + c2[0] * w2 + b[0] * w3,
                a[1] * w0 + c1[1] * w1 + c2[1] * w2 + b[1] * w3,
            ]);
        }
    }
    out
}

fn has_curves(s: &Shape) -> bool {
    s.ellipse.is_some() || s.ins.iter().chain(s.outs.iter()).any(|v| v[0].abs() > 1e-9 || v[1].abs() > 1e-9)
}

struct Mesh<'a> {
    verts: &'a mut Vec<V2>,
    cols: &'a mut Vec<[f32; 4]>,
    idx: &'a mut Vec<u32>,
}

/// Rellena y traza `s` en la malla. Devuelve la caja de lo añadido.
fn tessellate(s: &Shape, lod: f32, m: &mut Mesh, fill_t: &mut FillTessellator, stroke_t: &mut StrokeTessellator) -> Option<[f32; 4]> {
    let ring = flatten(s, lod);
    if ring.len() < 2 {
        return None;
    }
    let mut path_b = Path::builder();
    path_b.begin(point(ring[0][0], ring[0][1]));
    for p in &ring[1..] {
        path_b.line_to(point(p[0], p[1]));
    }
    path_b.end(s.closed);
    let path = path_b.build();
    let start = m.verts.len();
    let mut buf: VertexBuffers<[f32; 2], u32> = VertexBuffers::new();
    if s.closed && s.fill[3] > 0.0 && ring.len() >= 3 {
        let opts = FillOptions::tolerance(0.05).with_fill_rule(FillRule::EvenOdd);
        let base = m.verts.len() as u32;
        buf.vertices.clear();
        buf.indices.clear();
        if fill_t
            .tessellate_path(&path, &opts, &mut BuffersBuilder::new(&mut buf, |v: FillVertex| {
                let p = v.position();
                [p.x, p.y]
            }))
            .is_ok()
        {
            for v in &buf.vertices {
                m.verts.push(apply(&s.xf, *v));
                m.cols.push(s.fill);
            }
            m.idx.extend(buf.indices.iter().map(|i| i + base));
        }
    }
    if s.width > 0.0 && s.stroke[3] > 0.0 {
        let join = match s.join {
            1 => LineJoin::Round,
            2 => LineJoin::Bevel,
            _ => LineJoin::MiterClip,
        };
        let opts = StrokeOptions::tolerance((0.25 / lod.max(0.01)).min(1.0))
            .with_line_width(s.width)
            .with_line_join(join)
            .with_miter_limit(s.miter.max(1.0))
            .with_line_cap(LineCap::Butt);
        let base = m.verts.len() as u32;
        buf.vertices.clear();
        buf.indices.clear();
        if stroke_t
            .tessellate_path(&path, &opts, &mut BuffersBuilder::new(&mut buf, |v: StrokeVertex| {
                let p = v.position();
                [p.x, p.y]
            }))
            .is_ok()
        {
            for v in &buf.vertices {
                m.verts.push(apply(&s.xf, *v));
                m.cols.push(s.stroke);
            }
            m.idx.extend(buf.indices.iter().map(|i| i + base));
        }
    }
    let added = &m.verts[start..];
    if added.is_empty() {
        // sin nada visible: la caja del contorno (para el clic)
        let mut r = [f32::MAX, f32::MAX, f32::MIN, f32::MIN];
        for p in &ring {
            let q = apply(&s.xf, *p);
            r = [r[0].min(q[0]), r[1].min(q[1]), r[2].max(q[0]), r[3].max(q[1])];
        }
        return Some(r);
    }
    let mut r = [f32::MAX, f32::MAX, f32::MIN, f32::MIN];
    for q in added {
        r = [r[0].min(q[0]), r[1].min(q[1]), r[2].max(q[0]), r[3].max(q[1])];
    }
    Some(r)
}

/// Malla y cajas de un bloque de figuras.
pub fn mesh_tile(shapes: &[Shape], lod: f32, t: &mut Tile) {
    let mut fill_t = FillTessellator::new();
    let mut stroke_t = StrokeTessellator::new();
    let mut m = Mesh { verts: &mut t.verts, cols: &mut t.cols, idx: &mut t.idx };
    t.boxes = Vec::with_capacity(shapes.len() * 4);
    let mut all = [f32::MAX, f32::MAX, f32::MIN, f32::MIN];
    for s in shapes {
        let b = tessellate(s, lod, &mut m, &mut fill_t, &mut stroke_t).unwrap_or_else(|| {
            let p = apply(&s.xf, [0.0, 0.0]);
            [p[0], p[1], p[0], p[1]]
        });
        t.boxes.extend_from_slice(&b);
        all = [all[0].min(b[0]), all[1].min(b[1]), all[2].max(b[2]), all[3].max(b[3])];
        t.curves |= has_curves(s);
    }
    t.count = shapes.len();
    t.rect = if shapes.is_empty() { [0.0; 4] } else { all };
}

// ── SVG ─────────────────────────────────────────────────────────────────────
/// ¿Trazado sencillo? (igual que svg_import.gd::_simple_dict)
pub fn simple(p: &PathItem) -> bool {
    if p.subs.len() != 1 || p.grad.is_some() || p.dash.is_some() || p.opacity < 0.999 || !p.effects.is_empty() {
        return false;
    }
    let s = &p.subs[0];
    if s.anchors.len() < 2 {
        return false;
    }
    let closed = s.closed || (p.fill.is_some() && s.anchors.len() > 2);
    closed || p.stroke.is_none() || p.cap == 0
}

fn num(out: &mut String, v: f32) {
    let v = if v.is_finite() { v } else { 0.0 };
    let _ = write!(out, "{}", v);
}

fn arr(out: &mut String, a: &[V2]) {
    out.push('[');
    for (i, p) in a.iter().enumerate() {
        if i > 0 {
            out.push(',');
        }
        out.push('[');
        num(out, p[0]);
        out.push(',');
        num(out, p[1]);
        out.push(']');
    }
    out.push(']');
}

fn col4(out: &mut String, c: Option<[f32; 4]>) {
    let c = c.unwrap_or([0.0; 4]);
    out.push('[');
    for (i, v) in c.iter().enumerate() {
        if i > 0 {
            out.push(',');
        }
        num(out, *v);
    }
    out.push(']');
}

/// Nombres únicos como NameUtils.unique_name_in ("Trazado", "Trazado 2"…).
#[derive(Default)]
pub struct Names {
    taken: std::collections::HashSet<String>,
    next: HashMap<String, usize>,
}

fn stem(b: &str) -> String {
    let t = b.trim_end();
    if let Some(i) = t.rfind(' ') {
        if t[i + 1..].chars().all(|c| c.is_ascii_digit()) && i + 1 < t.len() {
            return t[..i].to_string();
        }
    }
    t.to_string()
}

impl Names {
    pub fn unique(&mut self, base: &str) -> String {
        let mut b = base.trim().to_string();
        if b.is_empty() {
            b = "Capa".into();
        }
        let mut n = b.clone();
        if self.taken.contains(&n) {
            b = stem(&b);
            let mut i = *self.next.get(&b).unwrap_or(&2);
            n = format!("{b} {i}");
            while self.taken.contains(&n) {
                i += 1;
                n = format!("{b} {i}");
            }
            self.next.insert(b, i + 1);
        }
        self.taken.insert(n.clone());
        n
    }
}

/// Figura sencilla del SVG → (JSON del serializador, forma a teselar).
fn svg_shape(p: &PathItem, name: &str) -> (String, Shape) {
    let s = &p.subs[0];
    let closed = s.closed || (p.fill.is_some() && s.anchors.len() > 2);
    let w = if p.stroke.is_some() { p.width } else { 0.0 };
    let mut j = String::with_capacity(64 + s.anchors.len() * 60);
    j.push_str("{\"kind\":\"path\",\"name\":");
    j.push_str(&serde_json::to_string(name).unwrap_or_else(|_| "\"Trazado\"".into()));
    j.push_str(",\"pos\":[0,0],\"rot\":0,\"scale\":[1,1],\"visible\":true,\"pts\":");
    arr(&mut j, &s.anchors);
    j.push_str(",\"in\":");
    arr(&mut j, &s.ins);
    j.push_str(",\"out\":");
    arr(&mut j, &s.outs);
    j.push_str(",\"path_closed\":");
    j.push_str(if closed { "true" } else { "false" });
    j.push_str(",\"fill\":");
    col4(&mut j, p.fill);
    j.push_str(",\"stroke\":");
    col4(&mut j, p.stroke);
    j.push_str(",\"stroke_w\":");
    num(&mut j, w);
    j.push('}');
    let shape = Shape {
        pts: s.anchors.clone(),
        ins: s.ins.clone(),
        outs: s.outs.clone(),
        closed,
        ring: false,
        fill: p.fill.unwrap_or([0.0; 4]),
        stroke: p.stroke.unwrap_or([0.0; 4]),
        width: w,
        join: 0,
        miter: 4.0,
        xf: ID,
        ellipse: None,
    };
    (j, shape)
}

/// Elementos importados → segmentos (bloques de `tile` figuras para los
/// tramos de ≥ `min_run` sencillas seguidas; el resto, elementos normales).
/// Nombres en orden (un hilo, barato); JSON, formas y mallas, por bloque en
/// todos los núcleos.
pub fn segments(items: Vec<Item>, lod: f32, min_run: usize, tile: usize) -> Vec<Segment> {
    let mut names = Names::default();
    enum Raw {
        Run(Vec<Item>),
        Items(Vec<Item>),
    }
    let mut raw: Vec<Raw> = Vec::new();
    let mut run: Vec<Item> = Vec::new();
    let flush = |raw: &mut Vec<Raw>, run: &mut Vec<Item>| {
        if run.is_empty() {
            return;
        }
        let r = std::mem::take(run);
        if r.len() >= min_run {
            raw.push(Raw::Run(r));
        } else {
            match raw.last_mut() {
                Some(Raw::Items(v)) => v.extend(r),
                _ => raw.push(Raw::Items(r)),
            }
        }
    };
    for mut it in items {
        let is_simple = matches!(&it, Item::Path(p) if simple(p));
        if let Item::Path(p) = &mut it {
            p.name = names.unique(&p.name);
        }
        if is_simple {
            run.push(it);
        } else {
            flush(&mut raw, &mut run);
            match raw.last_mut() {
                Some(Raw::Items(v)) => v.push(it),
                _ => raw.push(Raw::Items(vec![it])),
            }
        }
    }
    flush(&mut raw, &mut run);
    raw.into_iter()
        .map(|r| match r {
            Raw::Items(v) => Segment::Items(v),
            Raw::Run(v) => Segment::Bulk(
                v.par_chunks(tile)
                    .map(|chunk| {
                        let mut js: Vec<String> = Vec::with_capacity(chunk.len());
                        let mut sh: Vec<Shape> = Vec::with_capacity(chunk.len());
                        for it in chunk {
                            if let Item::Path(p) = it {
                                let (j, s) = svg_shape(p, &p.name);
                                js.push(j);
                                sh.push(s);
                            }
                        }
                        let mut t = Tile { json: js.join(","), ..Default::default() };
                        mesh_tile(&sh, lod, &mut t);
                        t
                    })
                    .collect(),
            ),
        })
        .collect()
}

// ── JSON del serializador (abrir .vtp, rehacer con más detalle) ──────────────
fn f(v: &Value, k: &str, d: f32) -> f32 {
    v.get(k).and_then(|x| x.as_f64()).map(|x| x as f32).unwrap_or(d)
}

fn v2(v: Option<&Value>, d: V2) -> V2 {
    match v.and_then(|x| x.as_array()) {
        Some(a) if a.len() >= 2 => [a[0].as_f64().unwrap_or(0.0) as f32, a[1].as_f64().unwrap_or(0.0) as f32],
        _ => d,
    }
}

fn v2s(v: Option<&Value>) -> Vec<V2> {
    v.and_then(|x| x.as_array()).map(|a| a.iter().map(|p| v2(Some(p), [0.0, 0.0])).collect()).unwrap_or_default()
}

fn c4(v: Option<&Value>, d: [f32; 4]) -> [f32; 4] {
    match v.and_then(|x| x.as_array()) {
        Some(a) if a.len() >= 3 => [
            a[0].as_f64().unwrap_or(0.0) as f32,
            a[1].as_f64().unwrap_or(0.0) as f32,
            a[2].as_f64().unwrap_or(0.0) as f32,
            a.get(3).and_then(|x| x.as_f64()).unwrap_or(1.0) as f32,
        ],
        _ => d,
    }
}

/// Diccionario del serializador → forma (las mismas figuras que admite
/// bulk_geom.gd: rect, elipse, estrella, polígono, trazado).
pub fn shape_from_json(d: &Value) -> Option<Shape> {
    let kind = d.get("kind")?.as_str()?;
    let pos = v2(d.get("pos"), [0.0, 0.0]);
    let sc = v2(d.get("scale"), [1.0, 1.0]);
    let rot = f(d, "rot", 0.0);
    let (sn, cs) = rot.sin_cos();
    let xf = [cs * sc[0], sn * sc[0], -sn * sc[1], cs * sc[1], pos[0], pos[1]];
    let mut s = Shape {
        fill: c4(d.get("fill"), [1.0, 1.0, 1.0, 1.0]),
        stroke: c4(d.get("stroke"), [0.0, 0.0, 0.0, 1.0]),
        width: f(d, "stroke_w", 0.0),
        join: d.get("stroke_join").and_then(|x| x.as_f64()).unwrap_or(0.0) as i64,
        miter: f(d, "stroke_miter_limit", 4.0),
        xf,
        closed: true,
        ring: true,
        ..Default::default()
    };
    match kind {
        "rect" => {
            let h = v2(d.get("size"), [40.0, 40.0]);
            let (x, y) = (h[0] * 0.5, h[1] * 0.5);
            s.pts = vec![[-x, -y], [x, -y], [x, y], [-x, y]];
        }
        "circle" => {
            let h = v2(d.get("size"), [40.0, 40.0]);
            if h[0] <= 0.0 || h[1] <= 0.0 {
                return None;
            }
            s.ellipse = Some([h[0] * 0.5, h[1] * 0.5]);
        }
        "star" => {
            let h = v2(d.get("size"), [50.0, 50.0]);
            let total = (f(d, "points_count", 5.0) as usize).max(2) * 2;
            let inner = f(d, "inner_radius_ratio", 0.382);
            let off = f(d, "star_angle", 0.0).to_radians() - std::f32::consts::FRAC_PI_2;
            s.pts = (0..total)
                .map(|i| {
                    let a = i as f32 * std::f32::consts::TAU / total as f32 + off;
                    let r = if i % 2 == 0 { 1.0 } else { inner };
                    [a.cos() * h[0] * 0.5 * r, a.sin() * h[1] * 0.5 * r]
                })
                .collect();
        }
        "poly" => {
            s.pts = v2s(d.get("verts"));
            s.closed = d.get("closed").and_then(|x| x.as_bool()).unwrap_or(true);
        }
        "path" => {
            s.pts = v2s(d.get("pts"));
            s.ins = v2s(d.get("in"));
            s.outs = v2s(d.get("out"));
            s.closed = d.get("path_closed").and_then(|x| x.as_bool()).unwrap_or(false);
            s.ring = false;
        }
        _ => return None,
    }
    Some(s)
}

/// Malla de varios bloques (cada uno, el JSON de sus figuras sin corchetes).
pub fn build_from_json(frags: &[String], lod: f32) -> Vec<Tile> {
    frags
        .par_iter()
        .map(|fr| {
            let mut t = Tile::default();
            let txt = format!("[{fr}]");
            let vals: Vec<Value> = serde_json::from_str(&txt).unwrap_or_default();
            let shapes: Vec<Shape> = vals
                .iter()
                .map(|v| {
                    shape_from_json(v).unwrap_or(Shape { xf: ID, ..Default::default() })
                })
                .collect();
            mesh_tile(&shapes, lod, &mut t);
            t
        })
        .collect()
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn rect_json_y_malla() {
        let j = r#"{"kind":"rect","name":"R","pos":[10,20],"rot":0,"scale":[1,1],"visible":true,"size":[10,8],"corner":0,"fill":[1,0,0,1],"stroke":[0,0,0,1],"stroke_w":1}"#;
        let t = &build_from_json(&[j.to_string()], 1.0)[0];
        assert_eq!(t.count, 1);
        assert!(t.idx.len() >= 6 && t.idx.len() % 3 == 0);
        // caja: 10±5.5, 20±4.5 (con medio trazo)
        assert!((t.boxes[0] - 4.5).abs() < 0.6 && (t.boxes[2] - 15.5).abs() < 0.6, "{:?}", t.boxes);
    }

    #[test]
    fn nombres_unicos() {
        let mut n = Names::default();
        assert_eq!(n.unique("Trazado"), "Trazado");
        assert_eq!(n.unique("Trazado"), "Trazado 2");
        assert_eq!(n.unique("Trazado"), "Trazado 3");
        assert_eq!(n.unique("pieza"), "pieza");
    }

    #[test]
    fn curvas_segun_zoom() {
        let s = Shape {
            pts: vec![[0.0, 0.0], [10.0, 0.0]],
            ins: vec![[0.0, 0.0], [0.0, 5.0]],
            outs: vec![[0.0, 5.0], [0.0, 0.0]],
            ..Default::default()
        };
        assert!(flatten(&s, 0.1).len() < flatten(&s, 8.0).len());
    }
}
