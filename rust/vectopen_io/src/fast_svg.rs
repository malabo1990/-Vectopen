//! VÍA RÁPIDA para SVG «planos» enormes (mapas, gráficos generados, exports
//! de miles de figuras): solo figuras básicas (rect sin redondeo, círculo,
//! elipse, línea, polilínea, polígono, trazado) hijas directas de <svg>, con
//! colores lisos, grosor, transform, extremos y regla de relleno. Lee el XML
//! una vez y convierte las figuras en TODOS los núcleos.
//! Con cualquier otra cosa (estilos, clases, grupos, <use>, degradados,
//! opacidad, máscaras, texto, imágenes, unidades raras…) devuelve None y se
//! usa usvg (svg.rs), que lo entiende todo. Mismo resultado que svg.rs para
//! lo que admite (mismo modelo: trazados con el transform ya aplicado).

use crate::model::{Builder, Doc, Item, PathItem, Rgba, Xf};
use rayon::prelude::*;
use std::str::FromStr;

const SHAPE_ATTRS: &[&str] = &[
    "id", "x", "y", "width", "height", "cx", "cy", "r", "rx", "ry", "x1", "y1", "x2", "y2", "points", "d",
    "fill", "stroke", "stroke-width", "transform", "stroke-linecap", "stroke-linejoin", "stroke-miterlimit",
    "fill-rule",
];
const ROOT_ATTRS: &[&str] = &["width", "height", "viewBox", "version", "id", "baseProfile", "preserveAspectRatio"];

/// Lee `bytes` por la vía rápida, o None si el SVG usa algo que esta vía no
/// admite (entonces hay que usar usvg).
pub fn try_parse(bytes: &[u8]) -> Option<Doc> {
    let text = std::str::from_utf8(bytes).ok()?;
    // filtro barato antes de nada: cosas que seguro no admite
    for bad in ["<style", "<g", "<use", "<defs", "<text", "<image", "<symbol", "<switch", "<a ", "<a>", "<!ENTITY", "style=", "class="] {
        if text.contains(bad) {
            return None;
        }
    }
    let opt = roxmltree::ParsingOptions { allow_dtd: false, ..Default::default() };
    let doc = roxmltree::Document::parse_with_options(text, opt).ok()?;
    let root = doc.root_element();
    if root.tag_name().name() != "svg" {
        return None;
    }
    for a in root.attributes() {
        if a.namespace().is_some() {
            continue; // xmlns:*, xml:space…
        }
        if !ROOT_ATTRS.contains(&a.name()) {
            return None;
        }
    }
    let w = length(root.attribute("width"));
    let h = length(root.attribute("height"));
    let vb: Option<Vec<f32>> = root
        .attribute("viewBox")
        .map(|s| s.split(|c: char| c == ',' || c.is_whitespace()).filter(|p| !p.is_empty()).filter_map(|p| p.parse().ok()).collect());
    let size = match (w, h, &vb) {
        (Some(w), Some(h), Some(v)) if v.len() == 4 => {
            // viewBox distinto del tamaño → escalado: lo hace usvg
            if v[0].abs() > 1e-4 || v[1].abs() > 1e-4 || (v[2] - w).abs() > 1e-3 || (v[3] - h).abs() > 1e-3 {
                return None;
            }
            [w, h]
        }
        (Some(w), Some(h), None) => [w, h],
        (None, None, Some(v)) if v.len() == 4 && v[0].abs() < 1e-4 && v[1].abs() < 1e-4 => [v[2], v[3]],
        _ => return None,
    };
    let mut nodes = Vec::new();
    for n in root.children() {
        if n.is_text() {
            if !n.text().unwrap_or("").trim().is_empty() {
                return None;
            }
            continue;
        }
        if n.is_comment() || n.is_pi() {
            continue;
        }
        if !n.is_element() {
            return None;
        }
        match n.tag_name().name() {
            "title" | "desc" | "metadata" => continue,
            "rect" | "circle" | "ellipse" | "line" | "polyline" | "polygon" | "path" => nodes.push(n),
            _ => return None,
        }
    }
    let items: Option<Vec<Option<Item>>> = nodes.par_iter().map(|n| shape(n)).collect();
    let mut d = Doc::new(size);
    d.items = items?.into_iter().flatten().collect();
    Some(d)
}

fn length(v: Option<&str>) -> Option<f32> {
    let s = v?.trim();
    let s = s.strip_suffix("px").unwrap_or(s);
    s.parse::<f32>().ok().filter(|x| x.is_finite() && *x > 0.0)
}

fn num(n: &roxmltree::Node, k: &str) -> Option<f32> {
    match n.attribute(k) {
        None => Some(0.0),
        Some(s) => {
            let s = s.trim();
            let s = s.strip_suffix("px").unwrap_or(s);
            s.parse::<f32>().ok().filter(|x| x.is_finite())
        }
    }
}

/// Color de pintura: Ok(None) = "none"; Err = no admitido (url, currentColor…).
fn paint(v: Option<&str>, default: Option<Rgba>) -> Result<Option<Rgba>, ()> {
    let s = match v {
        None => return Ok(default),
        Some(s) => s.trim(),
    };
    if s == "none" {
        return Ok(None);
    }
    if s.starts_with("url") || s.eq_ignore_ascii_case("currentcolor") || s == "inherit" {
        return Err(());
    }
    let c = svgtypes::Color::from_str(s).map_err(|_| ())?;
    Ok(Some([c.red as f32 / 255.0, c.green as f32 / 255.0, c.blue as f32 / 255.0, c.alpha as f32 / 255.0]))
}

/// Una figura → trazado (Ok(None) = invisible; Err = no admitida → usvg).
fn shape(n: &roxmltree::Node) -> Option<Option<Item>> {
    for a in n.attributes() {
        if a.namespace().is_some() || !SHAPE_ATTRS.contains(&a.name()) {
            return None;
        }
    }
    let m = match n.attribute("transform") {
        None => Xf::IDENTITY,
        Some(t) => {
            let t = svgtypes::Transform::from_str(t).ok()?;
            Xf { a: t.a as f32, b: t.b as f32, c: t.c as f32, d: t.d as f32, e: t.e as f32, f: t.f as f32 }
        }
    };
    let fill = paint(n.attribute("fill"), Some([0.0, 0.0, 0.0, 1.0])).ok()?;
    let mut stroke = paint(n.attribute("stroke"), None).ok()?;
    let sw = match n.attribute("stroke-width") {
        None => 1.0,
        Some(s) => s.trim().strip_suffix("px").unwrap_or(s.trim()).parse::<f32>().ok().filter(|x| x.is_finite())?,
    };
    if sw <= 0.0 {
        stroke = None;
    }
    let mut b = Builder::default();
    let p = |x: f32, y: f32| m.apply([x, y]);
    let tag = n.tag_name().name();
    let mut fill_ok = true;
    match tag {
        "rect" => {
            if n.attribute("rx").is_some() || n.attribute("ry").is_some() {
                return None;
            }
            let (x, y, w, h) = (num(n, "x")?, num(n, "y")?, num(n, "width")?, num(n, "height")?);
            if w <= 0.0 || h <= 0.0 {
                return Some(None);
            }
            b.move_to(p(x, y));
            b.line_to(p(x + w, y));
            b.line_to(p(x + w, y + h));
            b.line_to(p(x, y + h));
            b.close();
        }
        "circle" | "ellipse" => {
            let (cx, cy) = (num(n, "cx")?, num(n, "cy")?);
            let (rx, ry) = if tag == "circle" {
                let r = num(n, "r")?;
                (r, r)
            } else {
                (num(n, "rx")?, num(n, "ry")?)
            };
            if rx <= 0.0 || ry <= 0.0 {
                return Some(None);
            }
            // 4 arcos como cúbicas (como usvg / tiny-skia), desde (cx+rx, cy)
            const K: f32 = 0.552_284_8;
            let (kx, ky) = (rx * K, ry * K);
            b.move_to(p(cx + rx, cy));
            b.cubic_to(p(cx + rx, cy + ky), p(cx + kx, cy + ry), p(cx, cy + ry));
            b.cubic_to(p(cx - kx, cy + ry), p(cx - rx, cy + ky), p(cx - rx, cy));
            b.cubic_to(p(cx - rx, cy - ky), p(cx - kx, cy - ry), p(cx, cy - ry));
            b.cubic_to(p(cx + kx, cy - ry), p(cx + rx, cy - ky), p(cx + rx, cy));
            b.close();
        }
        "line" => {
            b.move_to(p(num(n, "x1")?, num(n, "y1")?));
            b.line_to(p(num(n, "x2")?, num(n, "y2")?));
            fill_ok = false;
        }
        "polyline" | "polygon" => {
            let pts = n.attribute("points").unwrap_or("");
            let mut first = true;
            for (x, y) in svgtypes::PointsParser::from(pts) {
                if first {
                    b.move_to(p(x as f32, y as f32));
                    first = false;
                } else {
                    b.line_to(p(x as f32, y as f32));
                }
            }
            if first {
                return Some(None);
            }
            if tag == "polygon" {
                b.close();
            }
        }
        "path" => {
            let d = n.attribute("d").unwrap_or("");
            for seg in svgtypes::SimplifyingPathParser::from(d) {
                match seg.ok()? {
                    svgtypes::SimplePathSegment::MoveTo { x, y } => b.move_to(p(x as f32, y as f32)),
                    svgtypes::SimplePathSegment::LineTo { x, y } => b.line_to(p(x as f32, y as f32)),
                    svgtypes::SimplePathSegment::Quadratic { x1, y1, x, y } => {
                        b.quad_to(p(x1 as f32, y1 as f32), p(x as f32, y as f32))
                    }
                    svgtypes::SimplePathSegment::CurveTo { x1, y1, x2, y2, x, y } => {
                        b.cubic_to(p(x1 as f32, y1 as f32), p(x2 as f32, y2 as f32), p(x as f32, y as f32))
                    }
                    svgtypes::SimplePathSegment::ClosePath => b.close(),
                }
            }
        }
        _ => return None,
    }
    let fill = if fill_ok { fill } else { None };
    if fill.is_none() && stroke.is_none() {
        return Some(None);
    }
    let subs = b.finish();
    if subs.is_empty() {
        return Some(None);
    }
    let cap = match n.attribute("stroke-linecap").map(|s| s.trim()) {
        None | Some("butt") => 0,
        Some("round") => 1,
        Some("square") => 2,
        _ => return None,
    };
    let miter_ok = match n.attribute("stroke-linejoin").map(|s| s.trim()) {
        None | Some("miter") | Some("round") | Some("bevel") | Some("miter-clip") | Some("arcs") => true,
        _ => false,
    };
    if !miter_ok {
        return None;
    }
    let evenodd = match n.attribute("fill-rule").map(|s| s.trim()) {
        None | Some("nonzero") => false,
        Some("evenodd") => true,
        _ => return None,
    };
    let name = n.attribute("id").filter(|s| !s.is_empty()).unwrap_or("Trazado").to_string();
    Some(Some(Item::Path(PathItem {
        subs,
        fill,
        stroke,
        grad: None,
        dash: None,
        width: if stroke.is_some() { sw * m.scale() } else { 0.0 },
        cap,
        evenodd,
        opacity: 1.0,
        name,
        effects: Vec::new(),
    })))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn plano_y_no_plano() {
        let ok = br##"<svg xmlns="http://www.w3.org/2000/svg" width="100" height="50"><rect x="1" y="2" width="10" height="5" fill="#ff0000" stroke="blue" stroke-width="2"/><circle cx="20" cy="20" r="5"/><path d="M0,0 L10,0 L5,8 Z" fill="none" stroke="#000"/></svg>"##;
        let d = try_parse(ok).expect("plano");
        assert_eq!(d.items.len(), 3);
        assert_eq!(d.size, [100.0, 50.0]);
        let usvg_doc = crate::svg::parse(ok).unwrap();
        assert_eq!(usvg_doc.items.len(), 3);
        // mismo rectángulo que usvg
        if let (Item::Path(a), Item::Path(b)) = (&d.items[0], &usvg_doc.items[0]) {
            assert_eq!(a.subs[0].anchors.len(), b.subs[0].anchors.len());
            assert_eq!(a.fill, b.fill);
            assert!((a.width - b.width).abs() < 1e-4);
        }
        for bad in [
            &br#"<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><g><rect width="1" height="1"/></g></svg>"#[..],
            br#"<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><rect width="1" height="1" opacity="0.5"/></svg>"#,
            br#"<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><rect width="1" height="1" style="fill:red"/></svg>"#,
            br#"<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10" viewBox="0 0 5 5"><rect width="1" height="1"/></svg>"#,
        ] {
            assert!(try_parse(bad).is_none());
        }
    }
}
